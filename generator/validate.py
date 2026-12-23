"""Check the generated CSV files and print a summary. Exit code 1 on any failure.

Usage:
    python3 generator/validate.py [--data data]
"""
import argparse
import csv
import re
import sys
from collections import Counter, defaultdict
from datetime import date, datetime, timedelta
from pathlib import Path

from generate import (
    COLUMNS, DAILY, DAYS, END, FULL, IVR_NAMES, MONTHS, QUEUE_NAMES, ROOT,
    SPIKE_END, SPIKE_START, START,
)

CALL_TARGET = 15000
errors = Counter()
examples = {}


def check(ok, message, detail=""):
    if not ok:
        errors[message] += 1
        examples.setdefault(message, detail)


def read(path):
    with open(path, newline="", encoding="utf-8") as f:
        reader = csv.reader(f)
        header = next(reader, [])
        return header, [dict(zip(header, row)) for row in reader]


def normalize_phone(value):
    digits = re.sub(r"\D", "", value)
    if digits.startswith("66") and len(digits) == 11:
        return "0" + digits[2:]
    if len(digits) == 9:
        return "0" + digits
    return digits


def parse_ticket_date(value):
    """Return (date, format name)."""
    if re.fullmatch(r"\d{4}-\d{2}-\d{2}", value):
        return date.fromisoformat(value), "iso"
    if re.fullmatch(r"\d{2}/\d{2}/\d{4}", value):
        return datetime.strptime(value, "%d/%m/%Y").date(), "slash"
    day, month, year = value.split("-")
    return date(int(year), MONTHS.index(month) + 1, int(day)), "month_name"


def phone_style(value):
    if value.startswith("+66"):
        return "+66"
    if "-" in value:
        return "dashed"
    if " " in value:
        return "spaced"
    return "no leading 0" if len(value) == 9 else "plain"


def load(data):
    """Read every dataset and compare the files with manifest.csv."""
    tables = defaultdict(list)  # name -> [(partition date or None, row)]
    found = {}
    for name in DAILY + FULL:
        if name in DAILY:
            paths = [(d, data / name / d.isoformat() / f"{name}.csv") for d in DAYS]
            on_disk = set((data / name).glob("*/*.csv"))
            check(on_disk == {p for _, p in paths}, "daily files do not cover the range", name)
        else:
            paths = [(None, data / name / f"{name}.csv")]
        for partition, path in paths:
            if not path.exists():
                check(False, "file missing", str(path))
                continue
            header, rows = read(path)
            check(header == COLUMNS[name], "wrong header", str(path))
            found[path.relative_to(data).as_posix()] = (partition, len(rows))
            tables[name].extend((partition, row) for row in rows)

    _, manifest = read(data / "manifest.csv")
    listed = {m["filename"]: m for m in manifest}
    check(len(listed) == len(manifest), "manifest has duplicate filenames")
    all_csv = {p.relative_to(data).as_posix() for p in data.rglob("*.csv")} - {"manifest.csv"}
    check(set(listed) == all_csv, "manifest file list differs from disk",
          str(sorted(set(listed) ^ all_csv)[:3]))
    for filename, entry in listed.items():
        if filename in found:
            partition, count = found[filename]
            check(int(entry["row_count"]) == count, "manifest row_count differs", filename)
            check(entry["date"] == (partition.isoformat() if partition else ""),
                  "manifest date differs", filename)
    return tables


def build_calls(rows):
    calls = []
    previous = 0
    for partition, row in rows:
        check(int(row["row_no"]) == previous + 1, "row_no is not continuous", row["row_no"])
        previous = int(row["row_no"])
        if row["call_date"]:
            check(row["call_date"] == partition.isoformat(), "call_date differs from file date",
                  row["row_no"])
            calls.append({"date": partition, "direction": row["direction"], "legs": []})
        check(bool(calls), "first row has no call_date")
        check(calls[-1]["date"] == partition, "call split across files", row["row_no"])
        calls[-1]["legs"].append(row)
    return calls


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--data", type=Path, default=ROOT / "data")
    data = parser.parse_args().data

    tables = load(data)
    agents = {r["extension"]: r for _, r in tables["agents"]}
    agent_names = {r["agent_name"] for r in agents.values()}
    agent_ids = {r["agent_id"] for r in agents.values()}
    categories = {r["category_name"] for _, r in tables["categories"]}

    signup = {}
    for partition, row in tables["customers"]:
        phone = normalize_phone(row["phone"])
        signed = date.fromisoformat(row["signup_date"])
        check(phone not in signup, "duplicate customer phone", phone)
        check(partition == max(signed, START), "customer in wrong file", row["customer_id"])
        check(signed <= END, "signup_date after range", row["customer_id"])
        signup[phone] = signed

    shifts = {}
    for partition, row in tables["agent_shifts"]:
        check(row["shift_date"] == partition.isoformat(), "shift in wrong file")
        check(row["agent_id"] in agent_ids, "unknown agent in shifts", row["agent_id"])
        shifts[(partition, row["agent_id"])] = (row["shift_start"], row["shift_end"],
                                                int(row["break_min"]))

    calls = build_calls(tables["call_logs"])
    busy = defaultdict(list)
    weekly = Counter()
    statuses, destinations, phone_styles = set(), set(), set()
    incoming = answered = within_sla = talk_answered = talk_all = callbacks = 0
    abandoned = []
    outbound_times = defaultdict(list)

    for call in calls:
        day, legs = call["date"], call["legs"]
        first = legs[0]
        inbound = call["direction"] == "inbound"
        phone_value = first["caller_id"] if inbound else first["destination"]
        phone = normalize_phone(phone_value)
        phone_styles.add(phone_style(phone_value))
        check(phone in signup, "call from unknown phone", phone_value)
        check(phone not in signup or signup[phone] <= day, "call before signup_date",
              f"row {first['row_no']}")

        agent_answer = None
        for leg in legs:
            statuses.add(leg["status"])
            check(int(leg["ringing"]) >= 0 and int(leg["talking"]) >= 0, "negative duration")
            if inbound:
                destination = leg["destination"]
                destinations.add(destination)
                if destination in IVR_NAMES or destination in QUEUE_NAMES:
                    continue
                check(destination in agents, "inbound agent leg is not an agent extension",
                      destination)
                extension = destination
            else:
                extension = leg["caller_id"]
                check(extension in agents, "outbound caller is not an agent extension", extension)
            if extension not in agents:
                continue
            start = datetime.fromisoformat(f"{day}T{leg['call_time']}")
            end = start + timedelta(seconds=int(leg["ringing"]) + int(leg["talking"]))
            agent_id = agents[extension]["agent_id"]
            busy[(day, agent_id)].append((start, end))
            talk_all += int(leg["talking"])
            shift = shifts.get((day, agent_id))
            check(shift is not None and shift[0] <= leg["call_time"][:5] < shift[1],
                  "agent call outside shift", f"row {leg['row_no']}")
            if inbound and leg["status"].lower() == "answered":
                agent_answer = leg

        started = datetime.fromisoformat(f"{day}T{first['call_time']}")
        if inbound:
            incoming += 1
            weekly[day - timedelta(days=day.weekday())] += 1
            if agent_answer:
                answered += 1
                talk_answered += int(agent_answer["talking"])
                within_sla += int(agent_answer["ringing"]) <= 20
            else:
                abandoned.append((phone, started))
        else:
            outbound_times[phone].append(started)

    for key, intervals in busy.items():
        intervals.sort()
        for (_, end), (start, _) in zip(intervals, intervals[1:]):
            check(start >= end, "agent has overlapping calls", f"{key[0]} {key[1]}")

    for phone, started in abandoned:
        callbacks += any(started < t <= started + timedelta(hours=24)
                         for t in outbound_times[phone])

    ticket_ids = set()
    closed_at = {}
    date_formats = set()
    for partition, row in tables["tickets"]:
        ticket_ids.add(row["ticket_id"])
        created, style = parse_ticket_date(row["date"])
        date_formats.add(style)
        check(created == partition, "ticket in wrong file", row["ticket_id"])
        phone = normalize_phone(row["customer_phone"])
        check(phone in signup, "ticket with unknown phone", row["ticket_id"])
        check(phone not in signup or signup[phone] <= created, "ticket before signup_date",
              row["ticket_id"])
        check(row["agent_name"] in agent_names, "unknown agent_name in tickets",
              row["agent_name"])
        check(row["category_name"] in categories, "unknown category_name in tickets",
              row["category_name"])
        check((row["status"] == "Closed") == bool(row["closed_date"]),
              "status and closed_date disagree", row["ticket_id"])
        if row["closed_date"]:
            closed, style = parse_ticket_date(row["closed_date"])
            date_formats.add(style)
            check(created <= closed <= END, "closed_date out of range", row["ticket_id"])
            check("08:00:00" <= row["closed_time"] <= "20:00:00",
                  "closed_time outside 08:00-20:00", row["ticket_id"])
            opened = datetime.fromisoformat(f"{created}T{row['created_time']}")
            closed_at[row["ticket_id"]] = datetime.fromisoformat(f"{closed}T{row['closed_time']}")
            check(closed_at[row["ticket_id"]] > opened, "ticket closed before it was opened",
                  row["ticket_id"])

    scores = []
    for partition, row in tables["csat_surveys"]:
        responded_time = datetime.fromisoformat(row["responded_at"])
        responded = responded_time.date()
        check(row["ticket_id"] in closed_at and responded_time > closed_at[row["ticket_id"]],
              "csat not after ticket close", row["survey_id"])
        check(row["ticket_id"] in ticket_ids, "csat ticket_id does not exist", row["ticket_id"])
        check(responded <= END, "responded_at after range", row["survey_id"])
        check(responded == partition, "csat in wrong file", row["survey_id"])
        check(row["score"] in "12345", "score out of range", row["score"])
        scores.append(int(row["score"]))

    check(abs(len(calls) - CALL_TARGET) <= CALL_TARGET * 0.10, "call volume off target",
          str(len(calls)))
    check(SPIKE_START == date(2026, 11, 9) and SPIKE_END == date(2026, 11, 15)
          and max(weekly, key=weekly.get) == SPIKE_START, "spike week is not 11-09 to 11-15",
          str(max(weekly, key=weekly.get)))
    check(statuses == {"answered", "Answered", "Waiting", "unanswered"}, "status variants",
          str(statuses))
    check(set(IVR_NAMES + QUEUE_NAMES) <= destinations, "IVR/Queue name variants")
    check(phone_styles == {"plain", "dashed", "spaced", "+66", "no leading 0"},
          "phone format variants", str(phone_styles))
    check(date_formats == {"iso", "slash", "month_name"}, "ticket date formats",
          str(date_formats))

    shift_seconds = sum(
        (datetime.strptime(end, "%H:%M") - datetime.strptime(start, "%H:%M")).seconds - brk * 60
        for start, end, brk in shifts.values())

    print(f"calls          {len(calls)} (inbound {incoming}, outbound {len(calls) - incoming})")
    print(f"answered       {answered}")
    print(f"abandon rate   {len(abandoned) / incoming:.1%}")
    print(f"sla_20s        {within_sla / incoming:.1%}")
    print(f"aht            {talk_answered / answered:.0f} s")
    print(f"callback rate  {callbacks / len(abandoned):.1%}")
    print(f"occupancy      {talk_all / shift_seconds:.1%}")
    print(f"tickets        {len(ticket_ids)}")
    print(f"csat           {sum(scores) / len(scores):.2f} ({len(scores)} responses)")

    if errors:
        print("\nFAILED")
        for message, count in errors.items():
            print(f"  {message}: {count} (e.g. {examples[message]})")
        sys.exit(1)
    print("\nAll checks passed")


if __name__ == "__main__":
    main()

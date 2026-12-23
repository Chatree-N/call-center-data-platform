"""Generate synthetic call center data: 7 CSV datasets and data/manifest.csv.

Standard library only. The same seed always produces the same bytes.

Usage:
    python3 generator/generate.py [--seed 42] [--out data]
"""
import argparse
import bisect
import csv
import heapq
import itertools
import random
import shutil
from datetime import date, datetime, time, timedelta
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HOLIDAYS_SEED = ROOT / "dbt" / "call_center" / "seeds" / "holidays.csv"

START = date(2026, 9, 1)
END = date(2026, 11, 30)
DAYS = [START + timedelta(days=i) for i in range((END - START).days + 1)]
SPIKE_START = date(2026, 11, 9)
SPIKE_END = date(2026, 11, 15)

# Volume: inbound + callbacks + follow-ups is about 15,000 calls
INBOUND_TARGET = 13000
FOLLOW_UP_TARGET = 1000
EXISTING_CUSTOMERS = 3200
NEW_CUSTOMERS = 800

COLUMNS = {
    "call_logs": ["row_no", "direction", "call_date", "call_time", "caller_id",
                  "destination", "status", "ringing", "talking"],
    "tickets": ["ticket_id", "date", "contact_name", "customer_phone", "service_type",
                "category_name", "auth_level", "created_time", "closed_date",
                "closed_time", "status", "priority", "is_escalated", "agent_name"],
    "customers": ["customer_id", "full_name", "phone", "customer_type", "segment",
                  "province", "signup_date"],
    "agents": ["agent_id", "agent_name", "extension", "team", "hire_date"],
    "categories": ["category_id", "category_name", "category_group"],
    "agent_shifts": ["shift_date", "agent_id", "shift_start", "shift_end", "break_min"],
    "csat_surveys": ["survey_id", "ticket_id", "score", "responded_at"],
}
DAILY = ["call_logs", "tickets", "customers", "agent_shifts", "csat_surveys"]
FULL = ["agents", "categories"]

# All people below are invented
AGENTS = [
    ("AG01", "Mintra Demowong", "101", "Team A", "2024-03-04"),
    ("AG02", "Korn Samplekul", "102", "Team A", "2024-07-15"),
    ("AG03", "Pim Mockchai", "103", "Team A", "2025-01-06"),
    ("AG04", "Tawan Testsiri", "104", "Team B", "2025-05-19"),
    ("AG05", "Nara Fakeporn", "105", "Team B", "2025-11-03"),
    ("AG06", "Beam Synthdee", "106", "Team B", "2026-02-02"),
]

CATEGORIES = [
    ("CT01", "Bill Inquiry", "Billing"),
    ("CT02", "Payment Problem", "Billing"),
    ("CT03", "Refund Request", "Billing"),
    ("CT04", "Internet Outage", "Technical"),
    ("CT05", "Slow Connection", "Technical"),
    ("CT06", "Device Setup", "Technical"),
    ("CT07", "Password Reset", "Account"),
    ("CT08", "Update Profile", "Account"),
    ("CT09", "Package Change", "Product"),
    ("CT10", "Promotion Info", "Product"),
    ("CT11", "Service Complaint", "Complaint"),
]
CATEGORY_WEIGHTS = [16, 9, 4, 13, 12, 7, 10, 5, 9, 10, 5]

NAME_HEADS = ["An", "Bo", "Cha", "Da", "Ek", "Fa", "Ka", "La", "Ma", "Na", "Pa", "Ra",
              "Sa", "Ta", "Wa", "Ya"]
NAME_TAILS = ["da", "karn", "lin", "mon", "nat", "pat", "rin", "sorn", "thip", "wat"]
SURNAME_HEADS = ["Arun", "Boon", "Chai", "Kit", "Mong", "Porn", "Rung", "Sri", "Thong",
                 "Wong"]
SURNAME_TAILS = ["demo", "mock", "sample", "synth", "test"]
PROVINCES = ["Bangkok", "Nonthaburi", "Pathum Thani", "Samut Prakan", "Chon Buri",
             "Chiang Mai", "Khon Kaen", "Nakhon Ratchasima", "Phuket", "Songkhla"]
PROVINCE_WEIGHTS = [38, 10, 8, 8, 9, 8, 7, 5, 4, 3]

IVR_NAMES = ["IVR", "IVR Main"]
QUEUE_NAMES = ["Queue", "Support Queue"]
MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov",
          "Dec"]

# Share of inbound calls per hour, 08:00-19:59: morning peak
HOURS = list(range(8, 20))
HOUR_WEIGHTS = [8, 14, 15, 13, 8, 8, 8, 8, 7, 5, 4, 2]


def read_holidays():
    with open(HOLIDAYS_SEED, newline="", encoding="utf-8") as f:
        return {date.fromisoformat(row["date"]) for row in csv.DictReader(f)}


def at(day, hour, minute=0, second=0):
    return datetime.combine(day, time(hour, minute, second))


def answered_status(rng):
    return rng.choice(["answered", "answered", "answered", "Answered"])


def format_phone(rng, phone):
    """Return the same number written in one of several dirty formats."""
    style = rng.choices(range(5), weights=[55, 15, 10, 10, 10])[0]
    if style == 1:
        return f"{phone[:3]}-{phone[3:6]}-{phone[6:]}"
    if style == 2:
        return f"{phone[:3]} {phone[3:6]} {phone[6:]}"
    if style == 3:
        return "+66" + phone[1:]
    if style == 4:
        return phone[1:]  # leading 0 lost
    return phone


def format_ticket_date(rng, day):
    style = rng.choices(range(3), weights=[60, 25, 15])[0]
    if style == 1:
        return day.strftime("%d/%m/%Y")
    if style == 2:
        return f"{day.day}-{MONTHS[day.month - 1]}-{day.year}"
    return day.isoformat()


def build_customers(rng):
    total = EXISTING_CUSTOMERS + NEW_CUSTOMERS
    # 010 is not an assigned Thai mobile prefix, so no real number is produced
    numbers = [f"010{n:07d}" for n in rng.sample(range(10 ** 7), total)]

    first_old = date(2024, 1, 1)
    old_span = (START - first_old).days
    signups = [first_old + timedelta(days=rng.randrange(old_span))
               for _ in range(EXISTING_CUSTOMERS)]
    signups += [rng.choice(DAYS) for _ in range(NEW_CUSTOMERS)]
    signups.sort()

    customers = []
    for i, (signup, phone) in enumerate(zip(signups, numbers), start=1):
        first = rng.choice(NAME_HEADS) + rng.choice(NAME_TAILS)
        last = rng.choice(SURNAME_HEADS) + rng.choice(SURNAME_TAILS)
        customers.append({
            "customer_id": f"CU{i:05d}",
            "full_name": f"{first} {last}",
            "phone": phone,
            "customer_type": rng.choices(["Individual", "Business"], [85, 15])[0],
            "segment": rng.choices(["Standard", "Silver", "Gold"], [70, 20, 10])[0],
            "province": rng.choices(PROVINCES, PROVINCE_WEIGHTS)[0],
            "signup_date": signup,
        })
    return customers


def build_shifts(holidays):
    """Weekdays: 3 early + 2 late. Weekends and holidays: 2 early + 1 late."""
    shifts = []
    next_agent = 0
    ids = [a[0] for a in AGENTS]
    for day in DAYS:
        quiet = day.weekday() >= 5 or day in holidays
        early, late = (2, 1) if quiet else (3, 2)
        on_duty = [ids[(next_agent + i) % len(ids)] for i in range(early + late)]
        next_agent = (next_agent + early + late) % len(ids)
        for i, agent_id in enumerate(on_duty):
            start_hour = 8 if i < early else 11
            shifts.append({
                "shift_date": day,
                "agent_id": agent_id,
                "start": at(day, start_hour),
                "end": at(day, start_hour + 9),
                "break_min": 60,
            })
    return shifts


def day_weight(rng, day, holidays):
    if day in holidays:
        weight = 0.45
    else:
        weight = {5: 0.6, 6: 0.45}.get(day.weekday(), 1.0)
    if SPIKE_START <= day <= SPIKE_END:
        weight *= 2.0
    return weight * rng.uniform(0.9, 1.1)


def random_time_of_day(rng, day):
    hour = rng.choices(HOURS, HOUR_WEIGHTS)[0]
    return at(day, hour, rng.randrange(60), rng.randrange(60))


class CallSimulator:
    """Replays calls in time order so that one agent never has two calls at once."""

    def __init__(self, rng, customers, shifts):
        self.rng = rng
        self.customers = customers
        self.signup_dates = [c["signup_date"] for c in customers]  # already sorted
        self.extensions = {a[0]: a[2] for a in AGENTS}
        self.agent_names = {a[0]: a[1] for a in AGENTS}
        self.shifts = {}
        for s in shifts:
            self.shifts.setdefault(s["shift_date"], []).append(s)
        self.free_at = {}  # (day, agent_id) -> datetime
        self.events = []
        self.sequence = itertools.count()
        self.calls = []  # (start, sequence, direction, legs)
        self.handled = []  # answered inbound calls, source of tickets

    def random_customer(self, day):
        """Only customers who have already signed up can call or be called."""
        eligible = bisect.bisect_right(self.signup_dates, day)
        return self.customers[self.rng.randrange(eligible)]

    def push(self, when, kind, customer):
        heapq.heappush(self.events, (when, next(self.sequence), kind, customer))

    def run(self, holidays):
        rng = self.rng
        weights = [day_weight(rng, day, holidays) for day in DAYS]
        total = sum(weights)
        for day, weight in zip(DAYS, weights):
            for _ in range(round(INBOUND_TARGET * weight / total)):
                self.push(random_time_of_day(rng, day), "inbound", self.random_customer(day))
            for _ in range(round(FOLLOW_UP_TARGET / len(DAYS))):
                self.push(random_time_of_day(rng, day), "outbound", self.random_customer(day))

        while self.events:
            when, _, kind, customer = heapq.heappop(self.events)
            if kind == "inbound":
                self.inbound(when, customer)
            else:
                self.outbound(when, customer)

    def next_agent(self, ready, exclude=()):
        """Return (start, agent_id) for the agent who can take a call soonest."""
        options = []
        for shift in self.shifts.get(ready.date(), []):
            agent_id = shift["agent_id"]
            if agent_id in exclude:
                continue
            start = max(ready, shift["start"],
                        self.free_at.get((ready.date(), agent_id), shift["start"]))
            if start < shift["end"]:
                options.append((start, self.rng.random(), agent_id))
        if not options:
            return None
        start, _, agent_id = min(options)
        return start, agent_id

    def occupy(self, agent_id, start, seconds):
        wrap_up = self.rng.randint(5, 30)
        self.free_at[(start.date(), agent_id)] = start + timedelta(seconds=seconds + wrap_up)

    def talk_seconds(self):
        return int(min(1800, max(20, self.rng.lognormvariate(5.4, 0.6))))

    def add_call(self, direction, start, legs):
        self.calls.append((start, next(self.sequence), direction, legs))

    def inbound(self, arrived, customer):
        rng = self.rng
        phone = format_phone(rng, customer["phone"])
        ivr_name = rng.choice(IVR_NAMES)
        legs = []

        def leg(when, destination, status, ringing, talking):
            legs.append({
                "time": when, "caller_id": phone, "destination": destination,
                "status": status, "ringing": ringing, "talking": talking,
            })

        if rng.random() < 0.035:  # hangs up inside the IVR
            leg(arrived, ivr_name, "unanswered", rng.randint(1, 5), rng.randint(0, 15))
            self.add_call("inbound", arrived, legs)
            self.schedule_callback(arrived, customer)
            return

        ivr_ring = rng.randint(0, 3)
        ivr_talk = rng.randint(10, 40)
        leg(arrived, ivr_name, answered_status(rng), ivr_ring, ivr_talk)
        queued = arrived + timedelta(seconds=ivr_ring + ivr_talk)
        queue_name = rng.choice(QUEUE_NAMES)

        choice = self.next_agent(queued)
        wait = int((choice[0] - queued).total_seconds()) if choice else None
        patience = int(min(600, rng.lognormvariate(4.5, 0.7)))
        impatient = rng.random() < 0.035  # leaves early even if an agent is free
        if choice is None or wait > patience or impatient:
            waited = patience if wait is None else min(patience, wait)
            if impatient:
                waited = rng.randint(3, 45)
            leg(queued, queue_name, "Waiting", waited, 0)
            self.add_call("inbound", arrived, legs)
            self.schedule_callback(queued + timedelta(seconds=waited), customer)
            return

        start, agent_id = choice
        leg(queued, queue_name, answered_status(rng), wait, 0)

        if rng.random() < 0.03:  # first agent does not pick up
            leg(start, self.extensions[agent_id], "unanswered", 30, 0)
            self.occupy(agent_id, start, 30)
            second = self.next_agent(start + timedelta(seconds=30), exclude=(agent_id,))
            if second is None or (second[0] - start).total_seconds() > 180:
                self.add_call("inbound", arrived, legs)
                self.schedule_callback(start + timedelta(seconds=30), customer)
                return
            start, agent_id = second

        ringing = rng.randint(21, 35) if rng.random() < 0.08 else rng.randint(2, 20)
        talking = self.talk_seconds()
        leg(start, self.extensions[agent_id], answered_status(rng), ringing, talking)
        self.occupy(agent_id, start, ringing + talking)
        self.add_call("inbound", arrived, legs)
        self.handled.append({
            "customer": customer, "agent_name": self.agent_names[agent_id],
            "answered_at": start + timedelta(seconds=ringing), "talking": talking,
        })

    def schedule_callback(self, abandoned_at, customer):
        """About 70% of abandoned calls are called back within 24 hours."""
        rng = self.rng
        if rng.random() >= 0.70:
            return
        when = abandoned_at + timedelta(seconds=rng.randint(300, 5400))
        if when > at(abandoned_at.date(), 19, 45):
            when = at(abandoned_at.date() + timedelta(days=1), 8, rng.randint(5, 59),
                      rng.randrange(60))
        if when.date() <= END and when - abandoned_at < timedelta(hours=24):
            self.push(when, "outbound", customer)

    def outbound(self, wanted, customer):
        rng = self.rng
        choice = self.next_agent(wanted)
        if choice is None:
            return
        start, agent_id = choice
        ringing = rng.randint(5, 30)
        connected = rng.random() < 0.78
        talking = int(self.talk_seconds() * 0.7) if connected else 0
        self.occupy(agent_id, start, ringing + talking)
        self.add_call("outbound", start, [{
            "time": start,
            "caller_id": self.extensions[agent_id],
            "destination": format_phone(rng, customer["phone"]),
            "status": answered_status(rng) if connected else "unanswered",
            "ringing": ringing,
            "talking": talking,
        }])

    def call_log_rows(self):
        """Legs of one call stay together; only the first leg carries call_date."""
        rows = {}
        row_no = 0
        for start, _, direction, legs in sorted(self.calls, key=lambda c: (c[0], c[1])):
            for index, leg in enumerate(legs):
                row_no += 1
                rows.setdefault(start.date(), []).append([
                    row_no, direction, start.date().isoformat() if index == 0 else "",
                    leg["time"].strftime("%H:%M:%S"), leg["caller_id"],
                    leg["destination"], leg["status"], leg["ringing"], leg["talking"],
                ])
        return rows


def closing_time(rng, created, hours):
    """Close after the ticket is created, between 08:00 and 20:00."""
    closed = (created + timedelta(hours=hours)).replace(microsecond=0)
    closed = max(closed, created + timedelta(minutes=1))
    day = closed.date()
    if closed > at(day, 20):  # too late in the day: next morning
        return at(day + timedelta(days=1), 8) + timedelta(seconds=rng.randrange(7200))
    if closed < at(day, 8):
        return at(day, 8) + timedelta(seconds=rng.randrange(7200))
    return closed


def build_tickets(rng, simulator):
    drafts = []
    for call in simulator.handled:
        if rng.random() < 0.65:
            delay = rng.randint(30, call["talking"] + 180)
            drafts.append((call["answered_at"] + timedelta(seconds=delay),
                           call["customer"], call["agent_name"]))
    # A few tickets have no matching call (walk-in, chat, e-mail)
    for _ in range(round(len(drafts) * 0.03)):
        day = rng.choice(DAYS)
        drafts.append((random_time_of_day(rng, day), simulator.random_customer(day),
                       rng.choice(AGENTS)[1]))
    drafts.sort(key=lambda d: d[0])

    range_end = at(END, 23, 59, 59)
    tickets = []
    for i, (created, customer, agent_name) in enumerate(drafts, start=1):
        category = rng.choices(CATEGORIES, CATEGORY_WEIGHTS)[0]
        priority = rng.choices(["Low", "Medium", "High", "Urgent"], [35, 45, 15, 5])[0]
        escalated = rng.random() < {"Low": 0.02, "Medium": 0.06, "High": 0.25,
                                    "Urgent": 0.55}[priority]
        service_type = "Complaint" if category[2] == "Complaint" else rng.choices(
            ["Inquiry", "Request", "Problem"], [45, 30, 25])[0]
        hours = rng.lognormvariate(1.5, 1.4) * (4 if escalated else 1)
        closed = closing_time(rng, created, hours)
        # Status is the snapshot at the end of the data range
        is_closed = closed <= range_end and rng.random() >= 0.02
        tickets.append({
            "created": created,
            "closed": closed if is_closed else None,
            "escalated": escalated,
            "row": [
                f"TK{i:06d}", format_ticket_date(rng, created.date()),
                customer["full_name"], format_phone(rng, customer["phone"]),
                service_type, category[1],
                rng.choices(["Verified", "Partial", "Unverified"], [80, 15, 5])[0],
                created.strftime("%H:%M:%S"),
                format_ticket_date(rng, closed.date()) if is_closed else "",
                closed.strftime("%H:%M:%S") if is_closed else "",
                "Closed" if is_closed else "Open",
                priority, "true" if escalated else "false", agent_name,
            ],
        })
    return tickets


def build_surveys(rng, tickets):
    responses = []
    for ticket in tickets:
        if ticket["closed"] is None or rng.random() >= 0.35:
            continue
        responded = ticket["closed"] + timedelta(seconds=rng.randint(3600, 48 * 3600))
        if responded.date() > END:
            continue
        weights = [12, 14, 22, 28, 24] if ticket["escalated"] else [3, 5, 12, 33, 47]
        score = rng.choices([1, 2, 3, 4, 5], weights)[0]
        responses.append((responded, ticket["row"][0], score))
    responses.sort()

    rows = {}
    for i, (responded, ticket_id, score) in enumerate(responses, start=1):
        rows.setdefault(responded.date(), []).append(
            [f"SV{i:06d}", ticket_id, score, responded.strftime("%Y-%m-%d %H:%M:%S")])
    return rows


def write_csv(path, header, rows):
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", newline="", encoding="utf-8") as f:
        writer = csv.writer(f, lineterminator="\n")
        writer.writerow(header)
        writer.writerows(rows)


def write_output(out, daily, full):
    for name in DAILY + FULL:
        shutil.rmtree(out / name, ignore_errors=True)

    manifest = []
    for name in DAILY:
        for day in DAYS:
            relative = f"{name}/{day.isoformat()}/{name}.csv"
            rows = daily[name].get(day, [])
            write_csv(out / relative, COLUMNS[name], rows)
            manifest.append([relative, day.isoformat(), len(rows)])
    for name in FULL:
        relative = f"{name}/{name}.csv"
        write_csv(out / relative, COLUMNS[name], full[name])
        manifest.append([relative, "", len(full[name])])

    write_csv(out / "manifest.csv", ["filename", "date", "row_count"], sorted(manifest))
    return manifest


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--out", type=Path, default=ROOT / "data")
    args = parser.parse_args()

    rng = random.Random(args.seed)
    holidays = read_holidays()

    customers = build_customers(rng)
    shifts = build_shifts(holidays)
    simulator = CallSimulator(rng, customers, shifts)
    simulator.run(holidays)
    tickets = build_tickets(rng, simulator)

    daily = {name: {} for name in DAILY}
    daily["call_logs"] = simulator.call_log_rows()
    for ticket in tickets:
        daily["tickets"].setdefault(ticket["created"].date(), []).append(ticket["row"])
    for c in customers:
        # Customers from before the range go into the first day (initial load)
        partition = max(c["signup_date"], START)
        daily["customers"].setdefault(partition, []).append([
            c["customer_id"], c["full_name"], format_phone(rng, c["phone"]),
            c["customer_type"], c["segment"], c["province"], c["signup_date"].isoformat(),
        ])
    for s in shifts:
        daily["agent_shifts"].setdefault(s["shift_date"], []).append([
            s["shift_date"].isoformat(), s["agent_id"], s["start"].strftime("%H:%M"),
            s["end"].strftime("%H:%M"), s["break_min"],
        ])
    daily["csat_surveys"] = build_surveys(rng, tickets)

    manifest = write_output(args.out, daily, {"agents": AGENTS, "categories": CATEGORIES})

    totals = {}
    for relative, _, count in manifest:
        name = relative.split("/")[0]
        totals[name] = totals.get(name, 0) + count
    print(f"Written to {args.out} (seed {args.seed})")
    for name in DAILY + FULL:
        print(f"  {name:<14}{totals[name]:>7} rows")


if __name__ == "__main__":
    main()

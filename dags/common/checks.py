"""Manifest lookup and file checks. No Airflow imports, so it can be tested anywhere."""
import csv
from pathlib import Path

DATA_DIR = Path("/opt/airflow/data")


def relative_path(table, ds, daily):
    """Path of a CSV inside data/, the same form as manifest.csv."""
    return f"{table}/{ds}/{table}.csv" if daily else f"{table}/{table}.csv"


def read_manifest(data_dir):
    """Return {filename: row_count}."""
    with open(Path(data_dir) / "manifest.csv", newline="", encoding="utf-8") as f:
        return {row["filename"]: int(row["row_count"]) for row in csv.DictReader(f)}


def expected_rows(data_dir, relative):
    manifest = read_manifest(data_dir)
    if relative not in manifest:
        raise ValueError(f"{relative} is not listed in manifest.csv")
    return manifest[relative]


def choose_branch(data_dir, relative):
    """Task to run after extract. A missing file is an error, also on a day with no rows."""
    path = Path(data_dir) / relative
    if not path.is_file():
        raise FileNotFoundError(path)
    return "check_data" if expected_rows(data_dir, relative) else "do_nothing"


def check_file(path, columns, rows_expected, key, non_negative=(), ranges=None):
    """Raise ValueError if the file is broken. Intentional dirty data is left to dbt."""
    with open(path, newline="", encoding="utf-8") as f:
        reader = csv.reader(f)
        header = next(reader, [])
        if header != list(columns):
            raise ValueError(f"{path}: wrong header {header}")
        rows = list(reader)

    problems = []
    if len(rows) != rows_expected:
        problems.append(f"{len(rows)} rows, manifest says {rows_expected}")

    seen = set()
    for line, values in enumerate(rows, start=2):
        if len(values) != len(header):
            problems.append(f"line {line}: {len(values)} fields")
            continue
        row = dict(zip(header, values))
        key_value = tuple(row[column] for column in key)
        if "" in key_value:
            problems.append(f"line {line}: empty key {key}")
        elif key_value in seen:
            problems.append(f"line {line}: duplicate key {key_value}")
        seen.add(key_value)
        for column in non_negative:
            if not row[column].isdigit():
                problems.append(f"line {line}: {column}={row[column]!r} is not a number >= 0")
        for column, (low, high) in (ranges or {}).items():
            if not (row[column].isdigit() and low <= int(row[column]) <= high):
                problems.append(f"line {line}: {column}={row[column]!r} not in {low}-{high}")

    if problems:
        raise ValueError(f"{path}: {len(problems)} problems, first: {problems[:5]}")

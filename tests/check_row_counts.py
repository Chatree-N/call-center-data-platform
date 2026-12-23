"""Compare every table and partition in BigQuery with data/manifest.csv.

Run inside the scheduler container (all tables, or only the ones named):
    docker compose exec airflow-scheduler python /opt/airflow/tests/check_row_counts.py [table ...]
"""
import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "dags"))

from airflow.providers.google.cloud.hooks.bigquery import BigQueryHook  # noqa: E402

from common import checks  # noqa: E402

LOCATION = "us-central1"


def expected_counts():
    """Return {table: {partition date, or None for a full table: rows}}."""
    tables = {}
    for relative, rows in checks.read_manifest(checks.DATA_DIR).items():
        parts = relative.split("/")
        partition = parts[1] if len(parts) == 3 else None
        tables.setdefault(parts[0], {})[partition] = rows
    return tables


def loaded_counts(client, table_id, daily):
    if daily:
        query = (f"SELECT CAST(_PARTITIONDATE AS STRING) AS day, COUNT(*) AS n "
                 f"FROM `{table_id}` GROUP BY day")
    else:
        query = f"SELECT CAST(NULL AS STRING) AS day, COUNT(*) AS n FROM `{table_id}`"
    return {row["day"]: row["n"] for row in client.query(query, location=LOCATION).result()}


def main():
    project = os.environ["GCP_PROJECT_ID"]
    dataset = os.environ["BQ_RAW_DATASET"]
    hook = BigQueryHook(gcp_conn_id="gcp_bq_loader", location=LOCATION)
    client = hook.get_client(project_id=project, location=LOCATION)

    expected = expected_counts()
    failed = 0
    for table in sys.argv[1:] or sorted(expected):
        want = {day: rows for day, rows in expected[table].items() if rows}
        try:
            got = loaded_counts(client, f"{project}.{dataset}.{table}", None not in expected[table])
        except Exception as error:  # e.g. table not loaded yet: report and go on
            failed += 1
            print(f"FAIL  {table}: {type(error).__name__}: {error}")
            continue
        different = sorted(
            (str(day) for day in set(want) | set(got) if want.get(day) != got.get(day)))
        failed += bool(different)
        status = "FAIL" if different else "OK  "
        note = f", {len(different)} dates differ, e.g. {different[:3]}" if different else ""
        print(f"{status}  {table}: BigQuery {sum(got.values())}, "
              f"manifest {sum(want.values())}{note}")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()

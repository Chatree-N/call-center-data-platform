"""Airflow DAG: call_logs CSV -> GCS -> BigQuery (daily partition)."""
from common.pipeline import build_dag

dag = build_dag(
    table="call_logs",
    schema=[
        ("row_no", "INTEGER"),
        ("direction", "STRING"),
        ("call_date", "DATE"),
        ("call_time", "TIME"),
        ("caller_id", "STRING"),
        ("destination", "STRING"),
        ("status", "STRING"),
        ("ringing", "INTEGER"),
        ("talking", "INTEGER"),
    ],
    key=["row_no"],
    daily=True,
    non_negative=["ringing", "talking"],
)

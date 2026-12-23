"""Airflow DAG: agent_shifts CSV -> GCS -> BigQuery (daily partition)."""
from common.pipeline import build_dag

dag = build_dag(
    table="agent_shifts",
    schema=[
        ("shift_date", "DATE"),
        ("agent_id", "STRING"),
        ("shift_start", "STRING"),
        ("shift_end", "STRING"),
        ("break_min", "INTEGER"),
    ],
    key=["shift_date", "agent_id"],
    daily=True,
    non_negative=["break_min"],
)

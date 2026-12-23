"""Airflow DAG: agents CSV -> GCS -> BigQuery (full load)."""
from common.pipeline import build_dag

dag = build_dag(
    table="agents",
    schema=[
        ("agent_id", "STRING"),
        ("agent_name", "STRING"),
        ("extension", "STRING"),
        ("team", "STRING"),
        ("hire_date", "DATE"),
    ],
    key=["agent_id"],
    daily=False,
)

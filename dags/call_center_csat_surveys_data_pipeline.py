"""Airflow DAG: csat_surveys CSV -> GCS -> BigQuery (daily partition)."""
from common.pipeline import build_dag

dag = build_dag(
    table="csat_surveys",
    schema=[
        ("survey_id", "STRING"),
        ("ticket_id", "STRING"),
        ("score", "INTEGER"),
        ("responded_at", "DATETIME"),
    ],
    key=["survey_id"],
    daily=True,
    ranges={"score": (1, 5)},
)

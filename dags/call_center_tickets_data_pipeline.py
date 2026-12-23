"""Airflow DAG: tickets CSV -> GCS -> BigQuery (daily partition)."""
from common.pipeline import build_dag

dag = build_dag(
    table="tickets",
    schema=[
        ("ticket_id", "STRING"),
        ("date", "STRING"),
        ("contact_name", "STRING"),
        ("customer_phone", "STRING"),
        ("service_type", "STRING"),
        ("category_name", "STRING"),
        ("auth_level", "STRING"),
        ("created_time", "STRING"),
        ("closed_date", "STRING"),
        ("closed_time", "STRING"),
        ("status", "STRING"),
        ("priority", "STRING"),
        ("is_escalated", "STRING"),
        ("agent_name", "STRING"),
    ],
    key=["ticket_id"],
    daily=True,
)

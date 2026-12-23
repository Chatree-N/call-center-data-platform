"""Airflow DAG: customers CSV -> GCS -> BigQuery (daily partition)."""
from common.pipeline import build_dag

dag = build_dag(
    table="customers",
    schema=[
        ("customer_id", "STRING"),
        ("full_name", "STRING"),
        ("phone", "STRING"),
        ("customer_type", "STRING"),
        ("segment", "STRING"),
        ("province", "STRING"),
        ("signup_date", "DATE"),
    ],
    key=["customer_id"],
    daily=True,
)

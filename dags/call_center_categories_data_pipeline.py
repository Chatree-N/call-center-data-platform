"""Airflow DAG: categories CSV -> GCS -> BigQuery (full load)."""
from common.pipeline import build_dag

dag = build_dag(
    table="categories",
    schema=[
        ("category_id", "STRING"),
        ("category_name", "STRING"),
        ("category_group", "STRING"),
    ],
    key=["category_id"],
    daily=False,
)

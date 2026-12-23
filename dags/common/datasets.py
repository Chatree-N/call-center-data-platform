"""Airflow Datasets that link the raw pipelines to the dbt DAG.

The URI only names the table. It has no project ID, bucket or dataset name.
Only the daily tables are used: agents and categories are loaded once (@once), so they would
never send a new event after the first run and the dbt DAG would wait for them forever.
"""

DAILY_RAW_TABLES = ["call_logs", "tickets", "customers", "agent_shifts", "csat_surveys"]


def raw_dataset(table):
    from airflow.datasets import Dataset  # imported here so tests can read the list without Airflow

    return Dataset(f"call_center://raw/{table}")

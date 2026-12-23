"""Check that the three Airflow GCP connections work, using only the granted permissions.

Run inside the scheduler container:
    docker compose exec airflow-scheduler python /opt/airflow/tests/check_connections.py
"""
import os
import sys

from airflow.providers.google.cloud.hooks.bigquery import BigQueryHook
from airflow.providers.google.cloud.hooks.gcs import GCSHook

PROJECT_ID = os.environ["GCP_PROJECT_ID"]
BUCKET = os.environ["GCS_BUCKET"]
DATASET = os.environ["BQ_RAW_DATASET"]
LOCATION = "us-central1"
TEST_OBJECT = "_check/connection.txt"


def bigquery_client(conn_id):
    hook = BigQueryHook(gcp_conn_id=conn_id, location=LOCATION)
    return hook.get_client(project_id=PROJECT_ID, location=LOCATION)


def check_uploader():
    """storage.objects.create and storage.objects.delete"""
    client = GCSHook(gcp_conn_id="gcp_gcs_uploader").get_conn()
    blob = client.bucket(BUCKET).blob(TEST_OBJECT)
    blob.upload_from_string("ok")
    blob.delete()


def check_loader():
    """storage.buckets.get and bigquery.jobs.create"""
    GCSHook(gcp_conn_id="gcp_bq_loader").get_conn().get_bucket(BUCKET)
    list(bigquery_client("gcp_bq_loader").query("SELECT 1").result())


def check_dbt():
    """bigquery.datasets.get"""
    bigquery_client("gcp_dbt").get_dataset(f"{PROJECT_ID}.{DATASET}")


def main():
    failed = 0
    for name, check in [("gcp_gcs_uploader", check_uploader),
                        ("gcp_bq_loader", check_loader),
                        ("gcp_dbt", check_dbt)]:
        try:
            check()
            print(f"OK    {name}")
        except Exception as error:  # report all three before exiting
            failed += 1
            print(f"FAIL  {name}: {type(error).__name__}: {error}")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()

"""Airflow DAG builder shared by the raw pipelines: data/ -> GCS -> BigQuery."""
import os
from datetime import timedelta

from airflow import DAG
from airflow.operators.empty import EmptyOperator
from airflow.operators.python import BranchPythonOperator, PythonOperator
from airflow.providers.google.cloud.hooks.bigquery import BigQueryHook
from airflow.providers.google.cloud.hooks.gcs import GCSHook
from airflow.utils import timezone
from google.cloud import bigquery

from common import checks
from common.datasets import raw_dataset

BUSINESS_DOMAIN = "call_center"
LOCATION = "us-central1"
UPLOAD_CONN_ID = "gcp_gcs_uploader"
LOAD_CONN_ID = "gcp_bq_loader"


def _object_name(table, ds):
    return f"raw/{BUSINESS_DOMAIN}/{table}/{ds}/{table}.csv"


def _bigquery_client():
    hook = BigQueryHook(gcp_conn_id=LOAD_CONN_ID, location=LOCATION)
    return hook.get_client(project_id=os.environ["GCP_PROJECT_ID"], location=LOCATION)


def _table_id(table):
    return f"{os.environ['GCP_PROJECT_ID']}.{os.environ['BQ_RAW_DATASET']}.{table}"


def _extract_data(table, daily, ds):
    return checks.choose_branch(checks.DATA_DIR, checks.relative_path(table, ds, daily))


def _check_data(table, daily, columns, key, non_negative, ranges, ds):
    relative = checks.relative_path(table, ds, daily)
    checks.check_file(
        checks.DATA_DIR / relative, columns,
        checks.expected_rows(checks.DATA_DIR, relative), key, non_negative, ranges,
    )


def _upload_to_gcs(table, daily, ds):
    client = GCSHook(gcp_conn_id=UPLOAD_CONN_ID).get_conn()
    blob = client.bucket(os.environ["GCS_BUCKET"]).blob(_object_name(table, ds))
    blob.upload_from_filename(str(checks.DATA_DIR / checks.relative_path(table, ds, daily)),
                              content_type="text/csv")


def _load_to_bigquery(table, daily, schema, ds, ds_nodash):
    job_config = bigquery.LoadJobConfig(
        schema=[bigquery.SchemaField(name, kind) for name, kind in schema],
        skip_leading_rows=1,
        source_format=bigquery.SourceFormat.CSV,
        write_disposition=bigquery.WriteDisposition.WRITE_TRUNCATE,
    )
    destination = _table_id(table)
    if daily:
        # Ingestion-time partition: only this day is overwritten, so reruns are safe
        job_config.time_partitioning = bigquery.TimePartitioning(
            type_=bigquery.TimePartitioningType.DAY)
        destination = f"{destination}${ds_nodash}"

    uri = f"gs://{os.environ['GCS_BUCKET']}/{_object_name(table, ds)}"
    job = _bigquery_client().load_table_from_uri(
        uri, destination, job_config=job_config, location=LOCATION)
    job.result()
    print(f"Loaded {job.output_rows} rows to {destination}")


def _check_row_count(table, daily, ds):
    query = f"SELECT COUNT(*) AS n FROM `{_table_id(table)}`"
    parameters = []
    if daily:
        query += " WHERE _PARTITIONDATE = @ds"
        parameters.append(bigquery.ScalarQueryParameter("ds", "DATE", ds))
    job = _bigquery_client().query(
        query, job_config=bigquery.QueryJobConfig(query_parameters=parameters),
        location=LOCATION)
    loaded = next(iter(job.result()))["n"]

    expected = checks.expected_rows(checks.DATA_DIR, checks.relative_path(table, ds, daily))
    if loaded != expected:
        raise ValueError(f"{table} {ds}: BigQuery has {loaded} rows, manifest says {expected}")
    print(f"{table} {ds}: {loaded} rows, same as manifest")


def build_dag(table, schema, key, daily, non_negative=(), ranges=None):
    """Daily tables follow the data range. Full tables are loaded once."""
    if daily:
        timing = {"schedule": "@daily", "end_date": timezone.datetime(2026, 11, 30)}
    else:
        timing = {"schedule": "@once"}

    with DAG(
        dag_id=f"call_center_{table}_data_pipeline",
        start_date=timezone.datetime(2026, 9, 1),
        catchup=False,
        max_active_runs=2,
        default_args={"owner": "airflow", "retries": 1, "retry_delay": timedelta(minutes=1)},
        tags=["call_center", "raw"],
        **timing,
    ) as dag:
        common = {"table": table, "daily": daily}

        extract_data = BranchPythonOperator(
            task_id="extract_data", python_callable=_extract_data, op_kwargs=common)
        do_nothing = EmptyOperator(task_id="do_nothing")
        check_data = PythonOperator(
            task_id="check_data", python_callable=_check_data,
            op_kwargs={**common, "columns": [name for name, _ in schema], "key": list(key),
                       "non_negative": list(non_negative), "ranges": ranges})
        upload_to_gcs = PythonOperator(
            task_id="upload_to_gcs", python_callable=_upload_to_gcs, op_kwargs=common)
        load_to_bigquery = PythonOperator(
            task_id="load_to_bigquery", python_callable=_load_to_bigquery,
            op_kwargs={**common, "schema": schema})
        check_row_count = PythonOperator(
            task_id="check_row_count", python_callable=_check_row_count, op_kwargs=common)
        # `end` runs after both branches (rows loaded, or a day with 0 rows), and not when a task failed.
        # So the Dataset event is sent exactly when the day finished well. An EmptyOperator with outlets is
        # still executed and records the event in Airflow 2.7.0. Full tables (@once) send no event.
        end = EmptyOperator(
            task_id="end", trigger_rule="none_failed_min_one_success",
            outlets=[raw_dataset(table)] if daily else [])

        extract_data >> check_data >> upload_to_gcs >> load_to_bigquery >> check_row_count >> end
        extract_data >> do_nothing >> end

    return dag

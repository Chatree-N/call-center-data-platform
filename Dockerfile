FROM apache/airflow:2.7.0

RUN pip install --no-cache-dir astronomer-cosmos==1.3.2 \
                               dbt-core==1.5.0 \
                               dbt-bigquery==1.5.0
                               
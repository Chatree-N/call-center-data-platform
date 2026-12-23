# Call Center Performance Data Platform

An end-to-end data pipeline that turns call center activity into daily KPIs for supervisors:
Python generator, Google Cloud Storage, BigQuery, dbt and Airflow.

> **All data is synthetic.** It is produced by `generator/` (seed 42). No real company, customer or staff data is used anywhere.
> Names are made up and phone numbers start with the fake prefix `010`.

## Overview
| | |
|---|---|
| Consumer | Call center supervisor |
| Output | BigQuery mart and report tables. A Data Studio dashboard with four pages is **in progress** (page-to-table map in [`docs/DASHBOARD_MAP.md`](docs/DASHBOARD_MAP.md)) |
| Freshness | Daily. The dbt DAG starts when the five daily raw tables are loaded |
| Data | 2026-09-01 to 2026-11-30 (91 days), 15,102 calls, 6 agents, 4,000 customers, 7,573 tickets, one spike week (2026-11-09 to 11-15) |

KPIs (definitions are written once in [`dbt/call_center/macros/kpi.sql`](dbt/call_center/macros/kpi.sql)):
- **Abandon rate** = abandoned inbound calls / inbound calls
- **SLA 20s** = answered calls where the answering agent's phone rang 20 seconds or less / inbound calls
- **AHT** = average talk time of answered inbound calls
- **Callback rate** = abandoned calls followed by any outbound call to the same customer within 24 hours / abandoned calls
- **CSAT** = average score of survey responses, always shown with the number of responses
- **Occupancy** (approximate) = agent talk time (inbound and outbound) / (shift time minus break). There is no hold or wrap-up data

Rates over a period are always `SUM(numerator) / SUM(denominator)`, never an average of daily percentages.

## Architecture
```mermaid
flowchart LR
    G["Python generator<br/>seed 42"] --> C["CSV files"]
    C --> S[("GCS bucket")]
    S --> R[("BigQuery raw")]
    R --> D["dbt<br/>staging, intermediate, marts"]
    D --> M[("BigQuery marts<br/>and reports")]
    M --> L["Data Studio<br/>in progress"]
    A{{"Airflow"}} -. "7 raw DAGs" .-> S
    A -. "7 raw DAGs" .-> R
    A -. "Cosmos DAG" .-> D
```

| Part | Choice |
|---|---|
| Orchestration | Airflow 2.7.0 on Docker, astronomer-cosmos 1.3.2 |
| Transformation | dbt 1.5.0 with dbt-bigquery 1.5.0, no dbt packages |
| Warehouse | BigQuery and GCS in `us-central1`, three service accounts with custom roles (uploader, loader, dbt) |
| Layers | raw -> staging (view) -> intermediate (table) -> marts (table, partitioned and clustered) |

### Pipeline
- **Raw load:** one DAG per raw table (7): extract, check, upload to GCS, load into BigQuery, compare the row count with `data/manifest.csv`.
  Daily tables go into an ingestion-time partition (`table$YYYYMMDD`, `WRITE_TRUNCATE`), so rerunning a day only overwrites that day.
- **dbt:** 22 models, 2 seeds and 249 tests. `call_center_dbt_prod` runs the project with target `prod` (25 Airflow tasks: 22 models,
  2 seeds and one `dbt_test` task) and starts by itself when the five daily raw DAGs have all sent an Airflow Dataset event.
  `dev` is for manual runs. A full run takes about 4 to 6 minutes on a laptop with 4 CPU and 5 GB.
- **Reports** (for Data Studio, totals first and rates computed from totals): `daily_kpi`, `interval_volume`, `agent_performance`,
  `abandoned_callback`, `category_performance`.

## Data model
Four fact tables (calls, tickets, CSAT responses, agent shifts) share four dimensions. Key columns:

```mermaid
erDiagram
    dim_date ||--o{ fct_calls : call_date
    dim_customers ||--o{ fct_calls : customer_id
    dim_agents ||--o{ fct_calls : "answered_agent_id, caller_agent_id"
    fct_calls |o--o{ fct_calls : first_callback_call_id
    dim_date ||--o{ fct_tickets : ticket_date
    dim_customers ||--o{ fct_tickets : customer_id
    dim_agents ||--o{ fct_tickets : agent_id
    dim_categories ||--o{ fct_tickets : category_id
    fct_calls |o--o{ fct_tickets : matched_call_id
    fct_tickets ||--o| fct_csat : ticket_id
    dim_date ||--o{ fct_csat : response_date
    dim_agents ||--o{ fct_csat : agent_id
    dim_agents ||--o{ fct_agent_shifts : agent_id
    dim_date ||--o{ fct_agent_shifts : shift_date
```

Columns, grain of every model and the report notes are in [`docs/DATA_MODEL.md`](docs/DATA_MODEL.md).
Customer names and phone numbers are removed in staging. A salted hash of the phone number is used only to join calls, tickets and
customers inside staging and intermediate, and no mart or report has a phone, a hash or a name (a dbt test checks the column names).

## Results
KPIs over the whole data range from `daily_kpi`, summed as described above. They agree with `generator/validate.py` (which prints them rounded)
and are the same on the dev target and on the prod target built by Airflow. Targets are the `kpi_targets` seed.

| KPI | Result | Target | vs target |
|---|---|---|---|
| Inbound calls / answered / abandoned | 12,998 / 11,414 / 1,584 | | |
| Abandon rate | 12.19% | 8% or lower | missed |
| SLA 20s | 80.94% | 80% or higher | met |
| AHT | 263.1 s | 300 s or lower | met |
| Callback rate | 70.08% (1,110 of 1,584, 846 of them answered) | 80% or higher | missed |
| Occupancy (approximate) | 28.74% | 30% or higher | missed |
| CSAT | 4.08 from 2,509 responses | 4.20 or higher | missed |

Dashboard screenshots will be added when the Data Studio part is done.

## Data quality
- **249 dbt tests:** generic tests (keys, relationships, accepted values, on models, seeds and the 7 sources) and 26 singular tests for
  business rules, for example: every inbound call is either answered or abandoned and never both, a CSAT response comes after its ticket was closed, a callback
  falls inside its 24 hour window, every report adds up to its facts, and no mart has a phone, hash or name column.
- **Acceptance test:** `kpi_acceptance_values` compares the report totals with the reference values printed by `generator/validate.py`
  (seed 42) with an explicit tolerance per KPI. The values only fit that seed.
- **Dirty data on purpose** (handled in staging): mixed `status` spelling, phone numbers in several formats (some without the leading 0),
  two naming variants for IVR and queue destinations, three date formats in tickets, blank `call_date` on later call legs, and no shared key
  between call logs and tickets (matched on phone and time window: 7,352 of 7,573 tickets are matched to a call).
- **Dev and prod comparison:** `dbt show -t prod -s compare_dev_prod --vars '{compare_schema: dbt_dev}' --output json --limit 30`
  compares every model of both targets (row counts and rows on only one side).

## Run it
Needs Python 3.9+, Docker (Colima with 4 CPU and 5 GB), a GCP project with billing, and service account keys in `keys/` (not committed;
see [GCP setup](#gcp-setup) below).

    python3 generator/generate.py && python3 generator/validate.py     # 7 datasets and data/manifest.csv, checks and summary
    cp .env.example .env              # fill in the values, set AIRFLOW_UID to `id -u`, DBT_PHONE_SALT to any random string
    colima start --cpu 4 --memory 5
    docker compose build && docker compose up airflow-init && docker compose up -d
    docker compose exec airflow-scheduler python /opt/airflow/tests/check_connections.py

Web UI: http://localhost:8080 (user and password `airflow`, local use only).

    # load raw tables (repeat for each daily DAG), then check the row counts
    docker compose exec airflow-scheduler airflow dags backfill call_center_call_logs_data_pipeline -s 2026-09-01 -e 2026-11-30
    docker compose exec airflow-scheduler python /opt/airflow/tests/check_row_counts.py
    # dbt by hand (dev), or let the dbt DAG run it (prod)
    docker compose exec airflow-scheduler bash -c 'cd /opt/airflow/dbt/call_center && dbt build -t dev'
    docker compose exec airflow-scheduler airflow dags unpause call_center_dbt_prod
    # docs and lineage (the analysis compare_dev_prod needs the var)
    docker compose exec airflow-scheduler bash -c 'cd /opt/airflow/dbt/call_center && dbt docs generate -t dev --vars "{compare_schema: dbt_dev}"'

The profile `config/profiles.yml` has no secrets: it reads the key from a file path and the project ID and salt from environment variables.
File checks run without Airflow: `python3 -m unittest discover -s tests`.

### GCP setup
Create these once, all in region `us-central1`:
- one Cloud Storage bucket for the raw files (`raw/call_center/<table>/<date>/<table>.csv`)
- one BigQuery dataset for the raw tables (`call_center_raw`)
- the dbt datasets are **not** created by hand: dbt creates `dbt_dev_*` (target `dev`) and `call_center_dbt_*` (target `prod`) itself
- three service accounts, each with a custom role that has only the permissions below, and a JSON key saved in `keys/`

| Service account | Custom role (level) | Permissions |
|---|---|---|
| `gcs-uploader` | uploader (bucket) | `storage.objects.create`, `storage.objects.delete` |
| `bq-loader` | reader (bucket) | `storage.objects.get`, `storage.buckets.get` |
| `bq-loader` | loader (project) | `bigquery.jobs.create`, `bigquery.tables.create`, `bigquery.tables.get`, `bigquery.tables.getData`, `bigquery.tables.update`, `bigquery.tables.updateData` |
| `dbt` | dbt (project) | `bigquery.datasets.create`, `bigquery.datasets.get`, `bigquery.jobs.create`, `bigquery.tables.create`, `bigquery.tables.get`, `bigquery.tables.getData`, `bigquery.tables.list`, `bigquery.routines.get`, `bigquery.routines.list` |

`bigquery.routines.*` is only needed for `dbt docs generate` (it reads `INFORMATION_SCHEMA.TABLE_OPTIONS` of the raw dataset).
Put the project ID, bucket and dataset names in `.env` (not committed).

## Lessons learned
1. **A green task is not a passing test.** The Cosmos 1.3.2 mode that runs all tests at the end passed `--select '[]'` to dbt, which found
   nothing and exited with code 0, so the task succeeded without running a single test. The fix is a test task of our own, and every run is
   checked by reading `PASS=…` in the log.
2. **`target-path`.** Every dbt task passed but then failed with `KeyError: 'target-path'` in the OpenLineage reader that Cosmos calls.
   Writing dbt's default value into `dbt_project.yml` fixed it.
3. **Profiles and the BigQuery location.** Cosmos 0.6.5 has no way to use an existing `profiles.yml`, needs the key contents in an Airflow
   connection, and (from reading its source, not tested here) builds a profile without `location`, while the raw data is in `us-central1`.
   Upgrading to 1.3.2 let the dbt DAG read the same profile as a manual run.
4. **A salt leaks through compiled SQL.** Cosmos stores compiled SQL in the Airflow database and the staging SQL contains the salt. It is
   switched off, and logs and the database are checked by counting matches without printing the value. The salt still sits in BigQuery view
   definitions, so the phone hash is practice in anonymization, not real protection.
5. **Do not average percentages.** Abandon rate is 12.19% from sums but 11.67% as the mean of daily rates, so reports keep numerators and
   denominators as columns.
6. **Build the agent-day table from all activity.** 146 agent-days have tickets and CSAT responses on days without a shift, so a shifts-only
   table would have lost them.
7. **Partition by load time.** `call_date` is blank on later legs and ticket dates have three formats, so raw tables use ingestion-time partitions.
8. **Never edit a test to make it pass.** When a number did not match, the cause was found first (for example `dbt show` cuts wide
   columns, so `--output json` is used to read results).

## Limitations
- Synthetic data only. Numbers describe the generator, not any real call center.
- Occupancy is approximate (no hold or wrap-up data). Tickets and calls have no shared key, so the match uses phone and time (7,352 of 7,573).
- The callback rate is not adjusted for 14 calls on the last day whose 24 hour window runs past the end of the data (`abandoned_callback.is_callback_window_complete`).
- Ticket `status` and `closed_*` are the values at the end of the data range (2026-11-30), not at the date of the file.
- Tests run once at the end of the dbt DAG, so a failing test is seen after the prod tables are already written.
- The dbt DAG was tested with 91 days of data and never with a day that has 0 rows.
- The dashboard is not finished. The pipeline runs on a laptop and is not deployed.

## Future improvements
- Finish the dashboard (step 8), add screenshots, and fill in the `url` of the exposures in `dbt/call_center/models/marts/reports/_exposures.yml`.
- Run the ingestion DAGs on a day with 0 rows to test the `do_nothing` branch.
- Define a tolerance for float columns in `compare_dev_prod`, so summation-order noise is not flagged.
- Run the dbt tests before the prod tables are written (for example build into a staging dataset, test, then swap).
- Add alerts when a DAG or the `dbt_test` task fails.
- Add CI that runs the unit tests and `dbt parse` on every change.
- Use incremental models if the data grows.

## References
Public documentation only:
- [dbt exposures](https://docs.getdbt.com/docs/build/exposures) and [data tests](https://docs.getdbt.com/docs/build/data-tests)
- [Apache Airflow: Datasets](https://airflow.apache.org/docs/apache-airflow/2.7.0/authoring-and-scheduling/datasets.html)
- [Astronomer Cosmos](https://astronomer.github.io/astronomer-cosmos/)
- [BigQuery: partitioned tables](https://cloud.google.com/bigquery/docs/partitioned-tables)
- [Looker Studio (formerly Data Studio)](https://support.google.com/looker-studio)

## Repo map
| Path | Content |
|---|---|
| `generator/` | synthetic data generator and checks |
| `dags/` | Airflow DAGs: 7 raw loads, 1 dbt DAG, shared code in `common/` |
| `dbt/call_center/` | models (staging, intermediate, marts, reports), macros, seeds, tests, `analyses/` |
| `config/` | dbt profile (no secrets) |
| `tests/` | file checks, connection and row count checks |
| `docs/` | [data model](docs/DATA_MODEL.md), [dashboard map](docs/DASHBOARD_MAP.md) |
| `data/`, `keys/`, `logs/` | generated CSV, service account keys, Airflow logs: not committed |

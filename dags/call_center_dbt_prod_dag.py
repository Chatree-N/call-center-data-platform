"""Airflow DAG: run the dbt project (target prod) with Cosmos after the daily raw tables are loaded.

- Starts when all 5 daily raw pipelines have sent a Dataset event (see common/datasets.py).
- Uses the same config/profiles.yml as a manual run: key file path and project ID come from there and
  from the container environment. No key content and no salt in this file or in an Airflow connection.
- Cosmos does not store the compiled SQL in Airflow (it contains the phone hash salt).
- Tests run once at the end by our own `dbt_test` task: `dbt test` for the whole project, including the
  singular tests that read several models. Cosmos 1.3.2 TestBehavior.AFTER_ALL is not used: it passes
  `--select '[]'`, dbt finds no node, prints "Nothing to do" and the task succeeds without running a test.
"""
from airflow.utils import timezone
from cosmos import DbtDag, DbtTestLocalOperator, ExecutionConfig, ProfileConfig, ProjectConfig, RenderConfig
from cosmos.constants import ExecutionMode, LoadMode, TestBehavior

from common.datasets import DAILY_RAW_TABLES, raw_dataset

DBT_PROJECT_PATH = "/opt/airflow/dbt/call_center"
DBT_PROFILES_PATH = "/opt/airflow/config/profiles.yml"

profile_config = ProfileConfig(
    profile_name="call_center",
    target_name="prod",  # datasets call_center_dbt_*; dev (dbt_dev_*) is for manual runs
    profiles_yml_filepath=DBT_PROFILES_PATH,
)

dbt_prod = DbtDag(
    dag_id="call_center_dbt_prod",
    project_config=ProjectConfig(dbt_project_path=DBT_PROJECT_PATH),
    profile_config=profile_config,
    render_config=RenderConfig(
        load_method=LoadMode.DBT_LS,
        test_behavior=TestBehavior.NONE,
        emit_datasets=False,
    ),
    execution_config=ExecutionConfig(execution_mode=ExecutionMode.LOCAL),
    operator_args={
        # Without append_env the dbt process gets no container environment (GCP_PROJECT_ID, DBT_PHONE_SALT, PATH)
        "append_env": True,
        # Compiled SQL of the staging models contains the salt, so it must not go to the Airflow database
        "should_store_compiled_sql": False,
    },
    schedule=[raw_dataset(table) for table in DAILY_RAW_TABLES],
    start_date=timezone.datetime(2026, 9, 1),
    catchup=False,
    max_active_runs=1,
    max_active_tasks=3,  # RAM: Colima has 5 GB, each dbt task is its own process
    default_args={"owner": "airflow", "retries": 0},
    tags=["call_center", "dbt", "prod"],
)

# No select and no exclude: dbt runs every test of the project after the last model task.
leaf_tasks = [task for task in dbt_prod.tasks if not task.downstream_task_ids]
dbt_test = DbtTestLocalOperator(
    task_id="dbt_test",
    dag=dbt_prod,
    project_dir=DBT_PROJECT_PATH,
    profile_config=profile_config,
    append_env=True,
    emit_datasets=False,
    should_store_compiled_sql=False,
)
leaf_tasks >> dbt_test

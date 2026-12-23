-- depends_on: {{ ref('dim_date') }}
-- depends_on: {{ ref('dim_customers') }}
-- depends_on: {{ ref('dim_agents') }}
-- depends_on: {{ ref('dim_categories') }}
-- depends_on: {{ ref('fct_calls') }}
-- depends_on: {{ ref('fct_tickets') }}
-- depends_on: {{ ref('fct_agent_shifts') }}
-- depends_on: {{ ref('fct_csat') }}
-- depends_on: {{ ref('daily_kpi') }}
-- depends_on: {{ ref('interval_volume') }}
-- depends_on: {{ ref('agent_performance') }}
-- depends_on: {{ ref('abandoned_callback') }}
-- depends_on: {{ ref('category_performance') }}
-- No customer name, phone number or phone hash may reach the marts dataset (core and reports;
-- the reports feed the dashboard). The dataset comes from the target, so it also works for prod. 0 rows = pass.
select table_name, column_name
from `{{ ref('dim_customers').database }}`.`{{ ref('dim_customers').schema }}`.INFORMATION_SCHEMA.COLUMNS
where regexp_contains(lower(column_name), r'phone|hash|full_name|contact_name|caller_id')

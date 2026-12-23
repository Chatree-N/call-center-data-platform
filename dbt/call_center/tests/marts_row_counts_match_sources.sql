-- A mart has as many rows as its source: joins must not add or drop rows. 0 rows = pass.
with counts as (

    select 'fct_calls' as model,
        (select count(*) from {{ ref('fct_calls') }}) as mart_rows,
        (select count(distinct call_id) from {{ ref('int_call_legs__sessionized') }}) as source_rows
    union all
    select 'fct_tickets',
        (select count(*) from {{ ref('fct_tickets') }}),
        (select count(*) from {{ ref('stg_tickets') }})
    union all
    select 'fct_csat',
        (select count(*) from {{ ref('fct_csat') }}),
        (select count(*) from {{ ref('stg_csat_surveys') }})
    union all
    select 'fct_agent_shifts',
        (select count(*) from {{ ref('fct_agent_shifts') }}),
        (select count(*) from {{ ref('stg_agent_shifts') }})
    union all
    select 'dim_customers',
        (select count(*) from {{ ref('dim_customers') }}),
        (select count(*) from {{ ref('stg_customers') }})
    union all
    select 'dim_agents',
        (select count(*) from {{ ref('dim_agents') }}),
        (select count(*) from {{ ref('stg_agents') }})
    union all
    select 'dim_categories',
        (select count(*) from {{ ref('dim_categories') }}),
        (select count(*) from {{ ref('stg_categories') }})

)

select * from counts where mart_rows != source_rows

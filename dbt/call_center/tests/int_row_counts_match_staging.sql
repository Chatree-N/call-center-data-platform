-- Joins must not add or drop rows. 0 rows = pass.
with counts as (

    select
        'call legs' as model,
        (select count(*) from {{ ref('int_call_legs__sessionized') }}) as intermediate_rows,
        (select count(*) from {{ ref('stg_call_logs') }}) as staging_rows

    union all

    select
        'tickets',
        (select count(*) from {{ ref('int_tickets__matched_to_calls') }}),
        (select count(*) from {{ ref('stg_tickets') }})

)

select * from counts where intermediate_rows != staging_rows

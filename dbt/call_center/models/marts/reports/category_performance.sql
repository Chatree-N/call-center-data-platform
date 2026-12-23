{{ config(
    partition_by={'field': 'date_day', 'data_type': 'date', 'granularity': 'day'},
    cluster_by=['category_id']
) }}

-- 1 row = 1 day x 1 category (page 4, Category), by the day the ticket was opened, every
-- category on every day even without tickets. Closing is the state at the end of the data range:
-- tickets opened late in the period that are still open are not in the average resolution time,
-- so it is lower for recent days (tickets_open shows how many are missing).
with grid as (

    select
        d.date_day,
        c.category_id,
        c.category_name,
        c.category_group
    from {{ ref('dim_date') }} as d
    cross join {{ ref('dim_categories') }} as c

),

tickets as (

    select
        ticket_date,
        category_id,
        count(*) as tickets_created,
        countif(is_closed) as tickets_closed,
        countif(not is_closed) as tickets_open,
        countif(is_escalated) as tickets_escalated,
        sum(if(is_closed, resolution_min, 0)) as resolution_min_sum
    from {{ ref('fct_tickets') }}
    group by ticket_date, category_id

),

counts as (

    select
        concat(g.category_id, '-', cast(g.date_day as string)) as category_day_id,
        g.date_day,
        g.category_id,
        g.category_name,
        g.category_group,
        coalesce(t.tickets_created, 0) as tickets_created,
        coalesce(t.tickets_closed, 0) as tickets_closed,
        coalesce(t.tickets_open, 0) as tickets_open,
        coalesce(t.tickets_escalated, 0) as tickets_escalated,
        coalesce(t.resolution_min_sum, 0) as resolution_min_sum
    from grid as g
    left join tickets as t on g.date_day = t.ticket_date and g.category_id = t.category_id

)

select
    *,
    {{ escalation_rate('tickets_escalated', 'tickets_created') }} as escalation_rate,
    {{ closed_rate('tickets_closed', 'tickets_created') }} as closed_rate,
    {{ avg_resolution_hours('resolution_min_sum', 'tickets_closed') }} as avg_resolution_hours
from counts

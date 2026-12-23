{{ config(
    partition_by={'field': 'ticket_date', 'data_type': 'date', 'granularity': 'day'},
    cluster_by=['category_id', 'agent_id']
) }}

-- 1 row = 1 ticket. status and closed_* are the values at the end of the data range.
select
    t.ticket_id,
    c.customer_id,
    a.agent_id,
    cat.category_id,
    t.ticket_date,
    t.created_at,
    t.closed_at,
    date(t.closed_at) as closed_date,
    t.status,
    t.status = 'Closed' as is_closed,
    t.priority,
    t.service_type,
    t.auth_level,
    t.is_escalated,
    datetime_diff(t.closed_at, t.created_at, minute) as resolution_min,
    m.is_matched,
    m.matched_call_id
from {{ ref('stg_tickets') }} as t
left join {{ ref('stg_customers') }} as c on t.customer_phone_hash = c.customer_phone_hash
left join {{ ref('dim_agents') }} as a on t.agent_name = a.agent_name
left join {{ ref('dim_categories') }} as cat on t.category_name = cat.category_name
left join {{ ref('int_tickets__matched_to_calls') }} as m on t.ticket_id = m.ticket_id

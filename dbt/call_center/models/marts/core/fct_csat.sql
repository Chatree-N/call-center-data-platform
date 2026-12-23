{{ config(
    partition_by={'field': 'response_date', 'data_type': 'date', 'granularity': 'day'},
    cluster_by=['category_id', 'agent_id']
) }}

-- 1 row = 1 CSAT response. Agent and category come from the ticket, not from the matched call.
-- The ticket side has 1 row per ticket_id, so the join cannot add rows.
select
    s.survey_id,
    s.ticket_id,
    s.score,
    s.responded_at,
    date(s.responded_at) as response_date,
    t.agent_id,
    t.category_id,
    t.customer_id
from {{ ref('stg_csat_surveys') }} as s
left join {{ ref('fct_tickets') }} as t on s.ticket_id = t.ticket_id

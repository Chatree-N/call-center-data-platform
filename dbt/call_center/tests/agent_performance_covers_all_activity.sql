-- Every agent-day with a shift, a call, a ticket or a CSAT response must be a row in
-- agent_performance (tickets and CSAT also fall on days without a shift). 0 rows = pass.
with activity as (

    select shift_date as activity_date, agent_id, 'shift' as source from {{ ref('fct_agent_shifts') }}
    union all
    select ticket_date, agent_id, 'ticket' from {{ ref('fct_tickets') }}
    union all
    select response_date, agent_id, 'csat' from {{ ref('fct_csat') }}
    union all
    select call_date, answered_agent_id, 'answered call' from {{ ref('fct_calls') }} where answered_agent_id is not null
    union all
    select call_date, caller_agent_id, 'outbound call' from {{ ref('fct_calls') }} where caller_agent_id is not null

)

select a.source, a.activity_date, a.agent_id
from activity as a
left join {{ ref('agent_performance') }} as p
    on a.activity_date = p.activity_date and a.agent_id = p.agent_id
where p.agent_day_id is null

union all
-- an agent-day row with no activity at all
select 'row without activity', p.activity_date, p.agent_id
from {{ ref('agent_performance') }} as p
where not p.has_shift and p.calls_answered = 0 and p.outbound_calls = 0
  and p.tickets_created = 0 and p.csat_responses = 0

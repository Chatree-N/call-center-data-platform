{{ config(
    partition_by={'field': 'activity_date', 'data_type': 'date', 'granularity': 'day'},
    cluster_by=['agent_id']
) }}

-- 1 row = 1 agent on 1 day with any activity (page 3, Agent). The key list is every agent-day
-- with a shift, a call, a ticket opened or a CSAT response, because tickets and CSAT also land
-- on days without a shift (a customer answers the survey days later). Such rows have
-- available_sec = 0 and no occupancy. AHT uses answered inbound calls only (outbound talk time
-- is kept apart); occupancy uses all talk time (inbound + outbound).
with keys as (

    select shift_date as activity_date, agent_id from {{ ref('fct_agent_shifts') }}
    union distinct
    select ticket_date, agent_id from {{ ref('fct_tickets') }}
    union distinct
    select response_date, agent_id from {{ ref('fct_csat') }}
    union distinct
    select call_date, answered_agent_id from {{ ref('fct_calls') }} where answered_agent_id is not null
    union distinct
    select call_date, caller_agent_id from {{ ref('fct_calls') }} where caller_agent_id is not null

),

tickets as (

    select
        ticket_date as activity_date,
        agent_id,
        count(*) as tickets_created
    from {{ ref('fct_tickets') }}
    group by ticket_date, agent_id

),

csat as (

    select
        response_date as activity_date,
        agent_id,
        count(*) as csat_responses,
        sum(score) as csat_score_sum
    from {{ ref('fct_csat') }}
    group by response_date, agent_id

),

counts as (

    select
        concat(k.agent_id, '-', cast(k.activity_date as string)) as agent_day_id,
        k.activity_date,
        k.agent_id,
        a.agent_name,
        a.team,
        s.shift_id is not null as has_shift,
        coalesce(s.available_min * 60, 0) as available_sec,
        coalesce(s.calls_answered, 0) as calls_answered,
        coalesce(s.inbound_talk_sec, 0) as inbound_talk_sec,
        coalesce(s.outbound_calls, 0) as outbound_calls,
        coalesce(s.outbound_talk_sec, 0) as outbound_talk_sec,
        coalesce(s.talk_sec, 0) as agent_talk_sec,
        coalesce(t.tickets_created, 0) as tickets_created,
        coalesce(c.csat_responses, 0) as csat_responses,
        coalesce(c.csat_score_sum, 0) as csat_score_sum
    from keys as k
    inner join {{ ref('dim_agents') }} as a on k.agent_id = a.agent_id
    left join {{ ref('fct_agent_shifts') }} as s
        on k.activity_date = s.shift_date and k.agent_id = s.agent_id
    left join tickets as t on k.activity_date = t.activity_date and k.agent_id = t.agent_id
    left join csat as c on k.activity_date = c.activity_date and k.agent_id = c.agent_id

)

select
    *,
    {{ aht_sec('inbound_talk_sec', 'calls_answered') }} as aht_sec,
    {{ occupancy('agent_talk_sec', 'available_sec') }} as occupancy,
    {{ csat_avg('csat_score_sum', 'csat_responses') }} as csat_avg
from counts

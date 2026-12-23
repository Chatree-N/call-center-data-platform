{{ config(
    partition_by={'field': 'shift_date', 'data_type': 'date', 'granularity': 'day'},
    cluster_by=['agent_id']
) }}

-- 1 row = 1 agent on 1 day: the shift plus the talk time of that agent, the parts of occupancy
-- (talk_sec / (available_min * 60)). The ratio itself is calculated in the reports.
with talk as (

    select
        call_date,
        answered_agent_id as agent_id,
        sum(talk_sec) as talk_sec,
        sum(if(direction = 'inbound', talk_sec, 0)) as inbound_talk_sec,
        sum(if(direction = 'outbound', talk_sec, 0)) as outbound_talk_sec,
        countif(is_answered) as calls_answered
    from {{ ref('fct_calls') }}
    where is_connected
    group by call_date, answered_agent_id

),

outbound as (

    select
        call_date,
        caller_agent_id as agent_id,
        count(*) as outbound_calls
    from {{ ref('fct_calls') }}
    where direction = 'outbound'
    group by call_date, caller_agent_id

)

select
    s.shift_id,
    s.shift_date,
    s.agent_id,
    s.shift_start_at,
    s.shift_end_at,
    s.scheduled_min,
    s.break_min,
    s.available_min,
    coalesce(t.talk_sec, 0) as talk_sec,
    coalesce(t.inbound_talk_sec, 0) as inbound_talk_sec,
    coalesce(t.outbound_talk_sec, 0) as outbound_talk_sec,
    coalesce(t.calls_answered, 0) as calls_answered,
    coalesce(o.outbound_calls, 0) as outbound_calls
from {{ ref('stg_agent_shifts') }} as s
left join talk as t on s.shift_date = t.call_date and s.agent_id = t.agent_id
left join outbound as o on s.shift_date = o.call_date and s.agent_id = o.agent_id

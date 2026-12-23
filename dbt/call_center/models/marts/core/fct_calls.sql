{{ config(
    partition_by={'field': 'call_date', 'data_type': 'date', 'granularity': 'day'},
    cluster_by=['direction', 'answered_agent_id']
) }}

-- 1 row = 1 call (inbound or outbound). Flags such as is_answered and is_abandoned are
-- inbound only (false for outbound calls). Tickets are counted per call, never joined.
with legs as (

    select * from {{ ref('int_call_legs__sessionized') }}

),

calls as (

    select
        call_id,
        any_value(call_date) as call_date,
        any_value(call_started_at) as call_started_at,
        max(leg_ended_at) as call_ended_at,
        any_value(direction) as direction,
        any_value(customer_id) as customer_id,
        count(*) as leg_count,
        array_agg(leg_type order by leg_seq desc limit 1)[offset(0)] as last_leg_type,
        logical_or(is_answered_agent_leg) as has_answered_agent_leg,
        logical_or(leg_type = 'agent' and status_clean = 'unanswered') as had_no_answer_leg,
        max(if(leg_type = 'queue', ringing_sec, null)) as queue_wait_sec,
        max(if(is_answered_agent_leg, agent_id, null)) as inbound_agent_id,
        max(if(is_answered_agent_leg, ringing_sec, null)) as inbound_ringing_sec,
        max(if(is_answered_agent_leg, talking_sec, null)) as inbound_talk_sec,
        max(if(leg_type = 'outbound', agent_id, null)) as caller_agent_id,
        max(if(leg_type = 'outbound', talking_sec, null)) as outbound_talk_sec,
        logical_or(leg_type = 'outbound' and status_clean = 'answered') as outbound_connected
    from legs
    group by call_id

),

classified as (

    select
        call_id,
        call_date,
        call_started_at,
        call_ended_at,
        direction,
        customer_id,
        leg_count,
        had_no_answer_leg,
        queue_wait_sec,
        caller_agent_id,
        direction = 'inbound' and has_answered_agent_leg as is_answered,
        direction = 'inbound' and not has_answered_agent_leg as is_abandoned,
        has_answered_agent_leg or outbound_connected as is_connected,
        case
            when has_answered_agent_leg then inbound_agent_id
            when outbound_connected then caller_agent_id
        end as answered_agent_id,
        -- ringing of the agent who really answered; earlier agents who did not pick up are not counted
        if(has_answered_agent_leg, inbound_ringing_sec, null) as agent_ringing_sec,
        case
            when has_answered_agent_leg then inbound_talk_sec
            when direction = 'outbound' then outbound_talk_sec
        end as talk_sec,
        if(
            direction = 'inbound' and not has_answered_agent_leg,
            case last_leg_type
                when 'ivr' then 'ivr'
                when 'queue' then 'queue'
                when 'agent' then 'agent_no_answer'
            end,
            null
        ) as abandon_stage,
        if(
            direction = 'inbound' and not has_answered_agent_leg,
            datetime_diff(call_ended_at, call_started_at, second),
            null
        ) as abandon_wait_sec
    from calls

),

callbacks as (

    -- one row per abandoned call: outbound calls to the same customer after it ended, within the window
    select
        a.call_id,
        count(*) as callback_attempts,
        min(o.call_started_at) as first_callback_at,
        array_agg(o.call_id order by o.call_started_at, o.call_id limit 1)[offset(0)] as first_callback_call_id,
        logical_or(o.is_connected) as callback_answered
    from classified as a
    inner join classified as o
        on a.customer_id = o.customer_id
        and o.direction = 'outbound'
        and o.call_started_at > a.call_ended_at
        and o.call_started_at <= datetime_add(
            a.call_ended_at, interval {{ var('callback_window_hours') }} hour
        )
    where a.is_abandoned
    group by a.call_id

),

ticket_counts as (

    select
        matched_call_id as call_id,
        count(*) as ticket_count
    from {{ ref('int_tickets__matched_to_calls') }}
    where is_matched
    group by matched_call_id

)

select
    c.call_id,
    c.customer_id,
    c.call_date,
    extract(hour from c.call_started_at) as call_hour,
    c.call_started_at,
    c.call_ended_at,
    c.direction,
    c.leg_count,
    c.answered_agent_id,
    c.caller_agent_id,
    c.is_answered,
    c.is_abandoned,
    c.abandon_stage,
    c.had_no_answer_leg,
    c.is_connected,
    coalesce(c.is_answered and c.agent_ringing_sec <= {{ var('sla_seconds') }}, false) as is_within_sla_20s,
    c.agent_ringing_sec,
    c.talk_sec,
    c.queue_wait_sec,
    c.abandon_wait_sec,
    coalesce(t.ticket_count, 0) as ticket_count,
    cb.call_id is not null as callback_made,
    coalesce(cb.callback_attempts, 0) as callback_attempts,
    cb.first_callback_call_id,
    cb.first_callback_at,
    datetime_diff(cb.first_callback_at, c.call_ended_at, second) / 60 as callback_delay_min,
    coalesce(cb.callback_answered, false) as callback_answered
from classified as c
left join callbacks as cb on c.call_id = cb.call_id
left join ticket_counts as t on c.call_id = t.call_id

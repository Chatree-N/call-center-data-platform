{{ config(
    partition_by={'field': 'call_date', 'data_type': 'date', 'granularity': 'day'},
    cluster_by=['abandon_stage']
) }}

-- 1 row = 1 abandoned inbound call (page 4, callback follow-up). No customer name or phone.
-- One outbound call can be the first callback of several abandoned calls of the same customer.
-- is_callback_window_complete is false when the 24 hours after the call run past the end of the
-- data range, so those calls cannot show a later callback. The callback rate is not adjusted for it.
select
    c.call_id,
    c.call_date,
    c.call_hour,
    c.call_started_at,
    c.call_ended_at,
    c.customer_id,
    cu.customer_type,
    cu.segment,
    c.abandon_stage,
    c.abandon_wait_sec,
    c.queue_wait_sec,
    c.had_no_answer_leg,
    c.callback_made,
    c.callback_attempts,
    c.callback_answered,
    case
        when not c.callback_made then 'no_callback'
        when c.callback_answered then 'answered'
        else 'not_answered'
    end as callback_status,
    c.first_callback_call_id,
    c.first_callback_at,
    c.callback_delay_min,
    case
        when not c.callback_made then 'no_callback'
        when c.callback_delay_min <= 30 then '<=30 min'
        when c.callback_delay_min <= 60 then '30-60 min'
        when c.callback_delay_min <= 240 then '1-4 h'
        else '4-24 h'
    end as callback_delay_bucket,
    cb.caller_agent_id as callback_agent_id,
    ag.agent_name as callback_agent_name,
    datetime_add(c.call_ended_at, interval {{ var('callback_window_hours') }} hour)
        <= datetime(date '{{ var("data_end_date") }}', time '23:59:59') as is_callback_window_complete
from {{ ref('fct_calls') }} as c
left join {{ ref('dim_customers') }} as cu on c.customer_id = cu.customer_id
left join {{ ref('fct_calls') }} as cb on c.first_callback_call_id = cb.call_id
left join {{ ref('dim_agents') }} as ag on cb.caller_agent_id = ag.agent_id
where c.is_abandoned

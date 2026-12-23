-- 1 row = 1 day (page 1, Overview). Totals first, rates last. For a period use
-- SUM(numerator) / SUM(denominator), never the average of the daily rates.
-- Targets come from the kpi_targets seed: the latest row with effective_from on or before the day.
with days as (

    select date_day, day_name, week_start_date, is_weekend, is_holiday
    from {{ ref('dim_date') }}

),

calls as (

    select
        call_date,
        countif(direction = 'inbound') as incoming,
        countif(is_answered) as answered,
        countif(is_abandoned) as abandoned,
        countif(abandon_stage = 'ivr') as abandoned_ivr,
        countif(abandon_stage = 'queue') as abandoned_queue,
        countif(abandon_stage = 'agent_no_answer') as abandoned_agent_no_answer,
        countif(is_within_sla_20s) as answered_within_sla,
        sum(if(is_answered, talk_sec, 0)) as talk_sec_answered,
        countif(callback_made) as callbacks_made,
        countif(callback_answered) as callbacks_answered,
        countif(direction = 'outbound') as outbound_calls
    from {{ ref('fct_calls') }}
    group by call_date

),

shifts as (

    select
        shift_date,
        sum(talk_sec) as agent_talk_sec,
        sum(available_min) * 60 as available_sec
    from {{ ref('fct_agent_shifts') }}
    group by shift_date

),

csat as (

    select
        response_date,
        count(*) as csat_responses,
        sum(score) as csat_score_sum
    from {{ ref('fct_csat') }}
    group by response_date

),

ranked_targets as (

    select
        d.date_day,
        t.kpi_name,
        t.target,
        row_number() over (
            partition by d.date_day, t.kpi_name
            order by t.effective_from desc
        ) as target_rank
    from days as d
    inner join {{ ref('kpi_targets') }} as t on t.effective_from <= d.date_day

),

targets as (

    select
        date_day,
        max(if(kpi_name = 'abandon_rate', target, null)) as target_abandon_rate,
        max(if(kpi_name = 'sla_20s', target, null)) as target_sla_20s,
        max(if(kpi_name = 'aht_sec', target, null)) as target_aht_sec,
        max(if(kpi_name = 'csat', target, null)) as target_csat,
        max(if(kpi_name = 'callback_rate', target, null)) as target_callback_rate,
        max(if(kpi_name = 'occupancy', target, null)) as target_occupancy
    from ranked_targets
    where target_rank = 1
    group by date_day

),

counts as (

    select
        d.date_day,
        d.day_name,
        d.week_start_date,
        d.is_weekend,
        d.is_holiday,
        coalesce(c.incoming, 0) as incoming,
        coalesce(c.answered, 0) as answered,
        coalesce(c.abandoned, 0) as abandoned,
        coalesce(c.abandoned_ivr, 0) as abandoned_ivr,
        coalesce(c.abandoned_queue, 0) as abandoned_queue,
        coalesce(c.abandoned_agent_no_answer, 0) as abandoned_agent_no_answer,
        coalesce(c.answered_within_sla, 0) as answered_within_sla,
        coalesce(c.talk_sec_answered, 0) as talk_sec_answered,
        coalesce(c.callbacks_made, 0) as callbacks_made,
        coalesce(c.callbacks_answered, 0) as callbacks_answered,
        coalesce(c.outbound_calls, 0) as outbound_calls,
        coalesce(s.agent_talk_sec, 0) as agent_talk_sec,
        coalesce(s.available_sec, 0) as available_sec,
        coalesce(cs.csat_responses, 0) as csat_responses,
        coalesce(cs.csat_score_sum, 0) as csat_score_sum,
        t.target_abandon_rate,
        t.target_sla_20s,
        t.target_aht_sec,
        t.target_csat,
        t.target_callback_rate,
        t.target_occupancy
    from days as d
    left join calls as c on d.date_day = c.call_date
    left join shifts as s on d.date_day = s.shift_date
    left join csat as cs on d.date_day = cs.response_date
    left join targets as t on d.date_day = t.date_day

)

select
    *,
    {{ abandon_rate('abandoned', 'incoming') }} as abandon_rate,
    {{ sla_rate('answered_within_sla', 'incoming') }} as sla_20s_rate,
    {{ aht_sec('talk_sec_answered', 'answered') }} as aht_sec,
    {{ callback_rate('callbacks_made', 'abandoned') }} as callback_rate,
    {{ occupancy('agent_talk_sec', 'available_sec') }} as occupancy,
    {{ csat_avg('csat_score_sum', 'csat_responses') }} as csat_avg
from counts

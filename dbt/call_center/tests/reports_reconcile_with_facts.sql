-- Every report must add up to the facts it comes from. 0 rows = pass.
with fct as (

    select
        count(*) as calls,
        countif(direction = 'inbound') as incoming,
        countif(is_answered) as answered,
        countif(is_abandoned) as abandoned,
        countif(abandon_stage = 'ivr') as abandoned_ivr,
        countif(abandon_stage = 'queue') as abandoned_queue,
        countif(abandon_stage = 'agent_no_answer') as abandoned_agent_no_answer,
        countif(is_within_sla_20s) as within_sla,
        countif(callback_made) as callbacks_made,
        countif(direction = 'outbound') as outbound_calls,
        sum(if(is_answered, talk_sec, 0)) as talk_sec_answered
    from {{ ref('fct_calls') }}

),

checks as (

    select 'daily_kpi incoming' as check_name, (select sum(incoming) from {{ ref('daily_kpi') }}) as report_value, incoming as fact_value from fct
    union all select 'daily_kpi answered', (select sum(answered) from {{ ref('daily_kpi') }}), answered from fct
    union all select 'daily_kpi abandoned', (select sum(abandoned) from {{ ref('daily_kpi') }}), abandoned from fct
    union all select 'daily_kpi abandoned_ivr', (select sum(abandoned_ivr) from {{ ref('daily_kpi') }}), abandoned_ivr from fct
    union all select 'daily_kpi abandoned_queue', (select sum(abandoned_queue) from {{ ref('daily_kpi') }}), abandoned_queue from fct
    union all select 'daily_kpi abandoned_agent_no_answer', (select sum(abandoned_agent_no_answer) from {{ ref('daily_kpi') }}), abandoned_agent_no_answer from fct
    union all select 'daily_kpi answered_within_sla', (select sum(answered_within_sla) from {{ ref('daily_kpi') }}), within_sla from fct
    union all select 'daily_kpi callbacks_made', (select sum(callbacks_made) from {{ ref('daily_kpi') }}), callbacks_made from fct
    union all select 'daily_kpi outbound_calls', (select sum(outbound_calls) from {{ ref('daily_kpi') }}), outbound_calls from fct
    union all select 'daily_kpi talk_sec_answered', (select sum(talk_sec_answered) from {{ ref('daily_kpi') }}), talk_sec_answered from fct
    union all select 'daily_kpi agent_talk_sec', (select sum(agent_talk_sec) from {{ ref('daily_kpi') }}), (select sum(talk_sec) from {{ ref('fct_agent_shifts') }})
    union all select 'daily_kpi available_sec', (select sum(available_sec) from {{ ref('daily_kpi') }}), (select sum(available_min) * 60 from {{ ref('fct_agent_shifts') }})
    union all select 'daily_kpi csat_responses', (select sum(csat_responses) from {{ ref('daily_kpi') }}), (select count(*) from {{ ref('fct_csat') }})
    union all select 'daily_kpi csat_score_sum', (select sum(csat_score_sum) from {{ ref('daily_kpi') }}), (select sum(score) from {{ ref('fct_csat') }})

    union all select 'interval_volume incoming', (select sum(incoming) from {{ ref('interval_volume') }}), incoming from fct
    union all select 'interval_volume answered', (select sum(answered) from {{ ref('interval_volume') }}), answered from fct
    union all select 'interval_volume abandoned', (select sum(abandoned) from {{ ref('interval_volume') }}), abandoned from fct
    union all select 'interval_volume answered_within_sla', (select sum(answered_within_sla) from {{ ref('interval_volume') }}), within_sla from fct
    union all select 'interval_volume outbound_calls', (select sum(outbound_calls) from {{ ref('interval_volume') }}), outbound_calls from fct

    union all select 'agent_performance calls_answered', (select sum(calls_answered) from {{ ref('agent_performance') }}), (select countif(is_answered and direction = 'inbound') from {{ ref('fct_calls') }})
    union all select 'agent_performance inbound_talk_sec', (select sum(inbound_talk_sec) from {{ ref('agent_performance') }}), talk_sec_answered from fct
    union all select 'agent_performance outbound_calls', (select sum(outbound_calls) from {{ ref('agent_performance') }}), (select sum(outbound_calls) from {{ ref('fct_agent_shifts') }})
    union all select 'agent_performance agent_talk_sec', (select sum(agent_talk_sec) from {{ ref('agent_performance') }}), (select sum(talk_sec) from {{ ref('fct_agent_shifts') }})
    union all select 'agent_performance available_sec', (select sum(available_sec) from {{ ref('agent_performance') }}), (select sum(available_min) * 60 from {{ ref('fct_agent_shifts') }})
    union all select 'agent_performance tickets_created', (select sum(tickets_created) from {{ ref('agent_performance') }}), (select count(*) from {{ ref('fct_tickets') }})
    union all select 'agent_performance csat_responses', (select sum(csat_responses) from {{ ref('agent_performance') }}), (select count(*) from {{ ref('fct_csat') }})
    union all select 'agent_performance csat_score_sum', (select sum(csat_score_sum) from {{ ref('agent_performance') }}), (select sum(score) from {{ ref('fct_csat') }})

    union all select 'abandoned_callback rows', (select count(*) from {{ ref('abandoned_callback') }}), abandoned from fct
    union all select 'abandoned_callback callback_made', (select countif(callback_made) from {{ ref('abandoned_callback') }}), callbacks_made from fct

    union all select 'category_performance tickets_created', (select sum(tickets_created) from {{ ref('category_performance') }}), (select count(*) from {{ ref('fct_tickets') }})
    union all select 'category_performance tickets_closed', (select sum(tickets_closed) from {{ ref('category_performance') }}), (select countif(is_closed) from {{ ref('fct_tickets') }})
    union all select 'category_performance tickets_escalated', (select sum(tickets_escalated) from {{ ref('category_performance') }}), (select countif(is_escalated) from {{ ref('fct_tickets') }})
    union all select 'category_performance resolution_min_sum', (select sum(resolution_min_sum) from {{ ref('category_performance') }}), (select sum(if(is_closed, resolution_min, 0)) from {{ ref('fct_tickets') }})

)

select check_name, report_value, fact_value from checks
where report_value is distinct from fact_value

union all

-- the day-level rows of daily_kpi must also match fct_calls day by day
select
    concat('daily_kpi day ', cast(k.date_day as string)),
    k.incoming * 1000000 + k.answered * 1000 + k.abandoned,
    coalesce(c.incoming, 0) * 1000000 + coalesce(c.answered, 0) * 1000 + coalesce(c.abandoned, 0)
from {{ ref('daily_kpi') }} as k
left join (
    select
        call_date,
        countif(direction = 'inbound') as incoming,
        countif(is_answered) as answered,
        countif(is_abandoned) as abandoned
    from {{ ref('fct_calls') }}
    group by call_date
) as c on k.date_day = c.call_date
where k.incoming != coalesce(c.incoming, 0)
   or k.answered != coalesce(c.answered, 0)
   or k.abandoned != coalesce(c.abandoned, 0)

union all

select concat('daily_kpi parts do not add up ', cast(date_day as string)), incoming, answered + abandoned
from {{ ref('daily_kpi') }}
where incoming != answered + abandoned
   or abandoned != abandoned_ivr + abandoned_queue + abandoned_agent_no_answer

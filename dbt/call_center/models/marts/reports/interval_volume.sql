{{ config(
    partition_by={'field': 'date_day', 'data_type': 'date', 'granularity': 'day'},
    cluster_by=['call_hour']
) }}

-- 1 row = 1 day x 1 hour (page 2, Interval), every hour of every day even without calls.
-- agents_on_shift counts agents whose shift covers the whole hour (break time is not placed in
-- the day, so an agent on break still counts). Summed over days it gives agent-hours.
with grid as (

    select
        d.date_day,
        d.day_name,
        d.is_weekend,
        d.is_holiday,
        call_hour,
        datetime_add(datetime(d.date_day), interval (call_hour) hour) as interval_start_at
    from {{ ref('dim_date') }} as d
    cross join unnest(
        generate_array({{ var('business_hour_start') }}, {{ var('business_hour_end') }})
    ) as call_hour

),

calls as (

    select
        call_date,
        call_hour,
        countif(direction = 'inbound') as incoming,
        countif(is_answered) as answered,
        countif(is_abandoned) as abandoned,
        countif(is_within_sla_20s) as answered_within_sla,
        countif(direction = 'outbound') as outbound_calls
    from {{ ref('fct_calls') }}
    group by call_date, call_hour

),

staffing as (

    select
        g.date_day,
        g.call_hour,
        count(*) as agents_on_shift
    from grid as g
    inner join {{ ref('fct_agent_shifts') }} as s
        on g.date_day = s.shift_date
        and s.shift_start_at <= g.interval_start_at
        and s.shift_end_at >= datetime_add(g.interval_start_at, interval 1 hour)
    group by g.date_day, g.call_hour

),

counts as (

    select
        concat(cast(g.date_day as string), '-', lpad(cast(g.call_hour as string), 2, '0')) as interval_id,
        g.date_day,
        g.call_hour,
        g.interval_start_at,
        g.day_name,
        g.is_weekend,
        g.is_holiday,
        coalesce(c.incoming, 0) as incoming,
        coalesce(c.answered, 0) as answered,
        coalesce(c.abandoned, 0) as abandoned,
        coalesce(c.answered_within_sla, 0) as answered_within_sla,
        coalesce(c.outbound_calls, 0) as outbound_calls,
        coalesce(s.agents_on_shift, 0) as agents_on_shift
    from grid as g
    left join calls as c on g.date_day = c.call_date and g.call_hour = c.call_hour
    left join staffing as s on g.date_day = s.date_day and g.call_hour = s.call_hour

)

select
    *,
    {{ abandon_rate('abandoned', 'incoming') }} as abandon_rate,
    {{ sla_rate('answered_within_sla', 'incoming') }} as sla_20s_rate,
    {{ calls_per_agent('incoming', 'agents_on_shift') }} as calls_per_agent
from counts

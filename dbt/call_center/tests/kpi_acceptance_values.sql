-- Reference values come from generator/validate.py run on the synthetic data with seed 42
-- (python3 generator/generate.py --seed 42). They are specific to that data: if the generator
-- or the seed changes, update the numbers from a new validate.py run, not to make this pass.
--
-- The reports are summed as SUM(numerator) / SUM(denominator) (never an average of daily
-- rates) and checked against those values. The division is written out here on purpose and
-- does not use the kpi macros, so a mistake in a macro cannot hide itself.
--
-- KPI               reference (validate.py)   tolerance
-- incoming          12,998                    0 (exact)
-- answered          11,414                    0 (exact)
-- csat_responses    2,509                     0 (exact)
-- abandon_rate      12.2%  (0.122)            +-0.0005 (validate.py prints one decimal of a percent)
-- sla_20s_rate      80.9%  (0.809)            +-0.0005
-- callback_rate     70.1%  (0.701)            +-0.0005
-- occupancy         28.7%  (0.287)            +-0.0005
-- aht_sec           263 s                     +-0.5 (validate.py prints whole seconds)
-- csat_avg          4.08                      +-0.005 (validate.py prints 2 decimals)
-- 0 rows = pass.
with totals as (

    select
        sum(incoming) as incoming,
        sum(answered) as answered,
        sum(abandoned) as abandoned,
        sum(answered_within_sla) as answered_within_sla,
        sum(talk_sec_answered) as talk_sec_answered,
        sum(callbacks_made) as callbacks_made,
        sum(agent_talk_sec) as agent_talk_sec,
        sum(available_sec) as available_sec,
        sum(csat_responses) as csat_responses,
        sum(csat_score_sum) as csat_score_sum
    from {{ ref('daily_kpi') }}

),

kpis as (

    select 'incoming' as kpi, cast(incoming as float64) as actual, 12998.0 as reference, 0.0 as tolerance from totals
    union all select 'answered', cast(answered as float64), 11414.0, 0.0 from totals
    union all select 'csat_responses', cast(csat_responses as float64), 2509.0, 0.0 from totals
    union all select 'abandon_rate', abandoned / incoming, 0.122, 0.0005 from totals
    union all select 'sla_20s_rate', answered_within_sla / incoming, 0.809, 0.0005 from totals
    union all select 'callback_rate', callbacks_made / abandoned, 0.701, 0.0005 from totals
    union all select 'occupancy', agent_talk_sec / available_sec, 0.287, 0.0005 from totals
    union all select 'aht_sec', talk_sec_answered / answered, 263.0, 0.5 from totals
    union all select 'csat_avg', csat_score_sum / csat_responses, 4.08, 0.005 from totals

)

select kpi, actual, reference, tolerance
from kpis
where actual is null or abs(actual - reference) > tolerance

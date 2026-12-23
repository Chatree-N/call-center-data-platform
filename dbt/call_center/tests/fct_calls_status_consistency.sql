-- Every inbound call is answered or abandoned (not both, not neither), the flags agree with
-- the agent and abandon stage, and the daily and total counts add up. 0 rows = pass.
select call_id as record_id, 'inbound call is answered and abandoned, or neither' as problem
from {{ ref('fct_calls') }}
where direction = 'inbound' and is_answered = is_abandoned

union all

select call_id, 'outbound call flagged answered or abandoned'
from {{ ref('fct_calls') }}
where direction = 'outbound' and (is_answered or is_abandoned)

union all

select call_id, 'answered flag and answered agent disagree'
from {{ ref('fct_calls') }}
where direction = 'inbound' and is_answered != (answered_agent_id is not null)

union all

select call_id, 'abandoned flag and abandon stage disagree'
from {{ ref('fct_calls') }}
where is_abandoned != (abandon_stage is not null)

union all

select call_id, 'within SLA but not answered'
from {{ ref('fct_calls') }}
where is_within_sla_20s and not is_answered

union all

select call_id, 'connected flag and answered agent disagree'
from {{ ref('fct_calls') }}
where is_connected != (answered_agent_id is not null)

union all

select cast(call_date as string), 'incoming is not answered + abandoned'
from {{ ref('fct_calls') }}
group by call_date
having countif(direction = 'inbound') != countif(is_answered) + countif(is_abandoned)

union all

select 'all', 'call count differs from call legs'
from (
    select
        (select count(*) from {{ ref('fct_calls') }}) as fact_rows,
        (select count(distinct call_id) from {{ ref('int_call_legs__sessionized') }}) as leg_calls
)
where fact_rows != leg_calls

union all

select 'all', 'answered inbound calls differ from answered agent legs'
from (
    select
        (select countif(is_answered) from {{ ref('fct_calls') }}) as fact_answered,
        (select countif(is_answered_agent_leg) from {{ ref('int_call_legs__sessionized') }}) as leg_answered
)
where fact_answered != leg_answered

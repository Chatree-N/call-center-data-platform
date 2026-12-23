-- A call has at most one answered agent leg, and it is the last leg. 0 rows = pass.
with calls as (

    select
        call_id,
        countif(is_answered_agent_leg) as answered_legs,
        max(leg_seq) as last_leg_seq,
        max(if(is_answered_agent_leg, leg_seq, null)) as answered_leg_seq
    from {{ ref('int_call_legs__sessionized') }}
    group by call_id

)

select call_id, 'more than one answered agent leg' as problem
from calls
where answered_legs > 1

union all

select call_id, 'answered agent leg is not the last leg'
from calls
where answered_legs = 1 and answered_leg_seq != last_leg_seq

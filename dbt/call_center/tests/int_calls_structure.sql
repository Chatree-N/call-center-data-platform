-- Every call has one first leg at position 1. Inbound calls run ivr -> queue -> agent legs,
-- outbound calls have one leg, and legs never go back in time. 0 rows = pass.
with legs as (

    select
        *,
        lag(leg_started_at) over (partition by call_id order by leg_seq) as previous_started_at
    from {{ ref('int_call_legs__sessionized') }}

),

calls as (

    select
        call_id,
        direction,
        count(*) as leg_count,
        countif(is_first_leg) as first_legs,
        countif(is_first_leg and leg_seq = 1) as first_legs_at_seq_1
    from legs
    group by call_id, direction

)

select call_id, 'not exactly one first leg at position 1' as problem
from calls
where first_legs != 1 or first_legs_at_seq_1 != 1

union all

select call_id, 'outbound call without exactly 1 leg'
from calls
where direction = 'outbound' and leg_count != 1

union all

select call_id, 'inbound call does not start with ivr'
from legs
where direction = 'inbound' and leg_seq = 1 and leg_type != 'ivr'

union all

select call_id, 'second inbound leg is not queue'
from legs
where direction = 'inbound' and leg_seq = 2 and leg_type != 'queue'

union all

select call_id, 'inbound leg after queue is not agent'
from legs
where direction = 'inbound' and leg_seq >= 3 and leg_type != 'agent'

union all

select call_id, 'leg starts before the previous leg'
from legs
where leg_started_at < previous_started_at

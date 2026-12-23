-- One agent cannot be on two legs at the same time. Legs that touch (one ends when the
-- next starts) are fine, so the comparison is strict. No call crosses midnight, so legs
-- are compared within the same day. 0 rows = pass.
with agent_legs as (

    select call_leg_id, row_no, agent_id, call_date, leg_started_at, leg_ended_at
    from {{ ref('int_call_legs__sessionized') }}
    where agent_id is not null

)

select
    a.call_leg_id,
    b.call_leg_id as overlaps_with,
    a.agent_id
from agent_legs as a
inner join agent_legs as b
    on a.agent_id = b.agent_id
    and a.call_date = b.call_date
    and a.row_no < b.row_no
    and a.leg_started_at < b.leg_ended_at
    and b.leg_started_at < a.leg_ended_at

-- An agent leg must start inside the shift of that agent on that day. 0 rows = pass.
select
    l.call_leg_id,
    l.agent_id,
    l.leg_started_at,
    s.shift_start_at,
    s.shift_end_at
from {{ ref('int_call_legs__sessionized') }} as l
left join {{ ref('stg_agent_shifts') }} as s
    on l.agent_id = s.agent_id
    and date(l.leg_started_at) = s.shift_date
where l.agent_id is not null
  and (
      s.shift_id is null
      or l.leg_started_at < s.shift_start_at
      or l.leg_started_at >= s.shift_end_at
  )

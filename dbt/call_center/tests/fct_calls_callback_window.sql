-- A callback is an outbound call to the same customer after an abandoned inbound call ended,
-- within callback_window_hours. 0 rows = pass.
select c.call_id as record_id, 'callback on a call that is not abandoned' as problem
from {{ ref('fct_calls') }} as c
where not c.is_abandoned
  and (c.callback_made or c.callback_attempts > 0 or c.first_callback_at is not null or c.callback_answered)

union all

select c.call_id, 'callback_made and callback_attempts disagree'
from {{ ref('fct_calls') }} as c
where c.callback_made != (c.callback_attempts > 0)

union all

select c.call_id, 'callback answered without a callback'
from {{ ref('fct_calls') }} as c
where c.callback_answered and not c.callback_made

union all

select c.call_id, 'first callback is not after the call or is later than the window'
from {{ ref('fct_calls') }} as c
where c.callback_made
  and (
      c.first_callback_at <= c.call_ended_at
      or c.first_callback_at > datetime_add(c.call_ended_at, interval {{ var('callback_window_hours') }} hour)
      or c.callback_delay_min <= 0
  )

union all

select c.call_id, 'first callback is not an outbound call to the same customer at that time'
from {{ ref('fct_calls') }} as c
left join {{ ref('fct_calls') }} as o on c.first_callback_call_id = o.call_id
where c.callback_made
  and (
      o.call_id is null
      or o.direction != 'outbound'
      or o.customer_id != c.customer_id
      or o.call_started_at != c.first_callback_at
  )

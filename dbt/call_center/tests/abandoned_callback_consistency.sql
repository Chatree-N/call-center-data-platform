-- abandoned_callback must agree with fct_calls and with itself. 0 rows = pass.
select call_id, 'not an abandoned inbound call in fct_calls' as problem
from {{ ref('abandoned_callback') }}
where call_id not in (
    select call_id from {{ ref('fct_calls') }} where is_abandoned and direction = 'inbound'
)

union all
select call_id, 'abandoned call missing from the report'
from {{ ref('fct_calls') }}
where is_abandoned
  and call_id not in (select call_id from {{ ref('abandoned_callback') }})

union all
select call_id, 'status or bucket disagrees with callback flags'
from {{ ref('abandoned_callback') }}
where (callback_status = 'no_callback') != (not callback_made)
   or (callback_status = 'answered') != (callback_made and callback_answered)
   or (callback_delay_bucket = 'no_callback') != (not callback_made)

union all
select call_id, 'callback fields missing or present against callback_made'
from {{ ref('abandoned_callback') }}
where (callback_made and (first_callback_call_id is null or first_callback_at is null
        or callback_delay_min is null or callback_agent_id is null or callback_agent_name is null))
   or (not callback_made and (first_callback_call_id is not null or first_callback_at is not null
        or callback_delay_min is not null or callback_agent_id is not null))

union all
select call_id, 'callback delay outside 0 to window hours'
from {{ ref('abandoned_callback') }}
where callback_made
  and (callback_delay_min < 0 or callback_delay_min > {{ var('callback_window_hours') }} * 60)

union all
select call_id, 'bucket does not match delay'
from {{ ref('abandoned_callback') }}
where callback_made
  and callback_delay_bucket != case
        when callback_delay_min <= 30 then '<=30 min'
        when callback_delay_min <= 60 then '30-60 min'
        when callback_delay_min <= 240 then '1-4 h'
        else '4-24 h'
      end

union all
-- a call whose 24h window is incomplete must really end within 24h of the data end
select call_id, 'window flag wrong'
from {{ ref('abandoned_callback') }}
where is_callback_window_complete
      != (datetime_add(call_ended_at, interval {{ var('callback_window_hours') }} hour)
          <= datetime(date '{{ var("data_end_date") }}', time '23:59:59'))

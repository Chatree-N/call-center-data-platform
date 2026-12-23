-- Talk time in a shift cannot exceed the available time, splits add up, and the total equals
-- the talk time of connected calls (no talk on a day without a shift). 0 rows = pass.
select shift_id as record_id, 'talk time is more than available time' as problem
from {{ ref('fct_agent_shifts') }}
where talk_sec > available_min * 60

union all

select shift_id, 'inbound + outbound talk differs from talk'
from {{ ref('fct_agent_shifts') }}
where inbound_talk_sec + outbound_talk_sec != talk_sec

union all

select 'all', 'talk in shifts differs from talk in calls'
from (
    select
        (select sum(talk_sec) from {{ ref('fct_agent_shifts') }}) as shift_talk,
        (select sum(talk_sec) from {{ ref('fct_calls') }} where is_connected) as call_talk
)
where shift_talk != call_talk

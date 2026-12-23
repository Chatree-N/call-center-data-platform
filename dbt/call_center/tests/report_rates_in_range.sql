-- Rates and averages must be possible values. 0 rows = pass.
select 'daily_kpi' as report, cast(date_day as string) as record_id, 'rate outside 0-1' as problem
from {{ ref('daily_kpi') }}
where abandon_rate not between 0 and 1 or sla_20s_rate not between 0 and 1
   or callback_rate not between 0 and 1 or occupancy not between 0 and 1

union all
select 'daily_kpi', cast(date_day as string), 'csat_avg outside 1-5 or aht negative'
from {{ ref('daily_kpi') }}
where csat_avg not between 1 and 5 or aht_sec < 0

union all
select 'daily_kpi', cast(date_day as string), 'rate present although its denominator is 0'
from {{ ref('daily_kpi') }}
where (incoming = 0 and (abandon_rate is not null or sla_20s_rate is not null))
   or (answered = 0 and aht_sec is not null)
   or (abandoned = 0 and callback_rate is not null)
   or (available_sec = 0 and occupancy is not null)
   or (csat_responses = 0 and csat_avg is not null)

union all
select 'interval_volume', interval_id, 'rate outside 0-1 or negative calls_per_agent'
from {{ ref('interval_volume') }}
where abandon_rate not between 0 and 1 or sla_20s_rate not between 0 and 1 or calls_per_agent < 0

union all
select 'interval_volume', interval_id, 'rate present although its denominator is 0'
from {{ ref('interval_volume') }}
where (incoming = 0 and (abandon_rate is not null or sla_20s_rate is not null))
   or (agents_on_shift = 0 and calls_per_agent is not null)

union all
select 'agent_performance', agent_day_id, 'occupancy outside 0-1, csat_avg outside 1-5 or aht negative'
from {{ ref('agent_performance') }}
where occupancy not between 0 and 1 or csat_avg not between 1 and 5 or aht_sec < 0

union all
select 'agent_performance', agent_day_id, 'no shift but available time, or no available time but occupancy'
from {{ ref('agent_performance') }}
where (not has_shift and available_sec != 0)
   or (available_sec = 0 and occupancy is not null)
   or (has_shift and available_sec <= 0)

union all
select 'category_performance', category_day_id, 'rate outside 0-1 or negative resolution time'
from {{ ref('category_performance') }}
where escalation_rate not between 0 and 1 or closed_rate not between 0 and 1 or avg_resolution_hours < 0

union all
select 'category_performance', category_day_id, 'closed + open != created, or rate present with no tickets'
from {{ ref('category_performance') }}
where tickets_closed + tickets_open != tickets_created
   or (tickets_created = 0 and (escalation_rate is not null or closed_rate is not null))
   or (tickets_closed = 0 and avg_resolution_hours is not null)

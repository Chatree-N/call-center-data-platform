-- One row per day x hour (business hours), zero-filled, and no inbound call is left outside the
-- grid. 0 rows = pass.
select 'grid size' as problem,
       concat('rows ', cast(r.n as string), ', expected ', cast(e.n as string)) as detail
from (select count(*) as n from {{ ref('interval_volume') }}) as r
cross join (
    select count(*) * ({{ var('business_hour_end') }} - {{ var('business_hour_start') }} + 1) as n
    from {{ ref('dim_date') }}
) as e
where r.n != e.n

union all
select 'duplicate day and hour', interval_id
from {{ ref('interval_volume') }}
group by interval_id
having count(*) > 1

union all
select 'null count in a zero-filled column', interval_id
from {{ ref('interval_volume') }}
where incoming is null or answered is null or abandoned is null
   or answered_within_sla is null or outbound_calls is null or agents_on_shift is null

union all
select 'inbound call outside business hours', call_id
from {{ ref('fct_calls') }}
where direction = 'inbound'
  and call_hour not between {{ var('business_hour_start') }} and {{ var('business_hour_end') }}

union all
select 'interval_start_at does not match date and hour', interval_id
from {{ ref('interval_volume') }}
where interval_start_at != datetime_add(datetime(date_day), interval call_hour hour)

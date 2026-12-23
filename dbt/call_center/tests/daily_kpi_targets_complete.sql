-- Every day has all 6 targets and the report has one row per day of dim_date. 0 rows = pass.
select cast(date_day as string) as record_id, 'missing target' as problem
from {{ ref('daily_kpi') }}
where target_abandon_rate is null or target_sla_20s is null or target_aht_sec is null
   or target_csat is null or target_callback_rate is null or target_occupancy is null

union all
select cast(date_day as string), 'duplicate day'
from {{ ref('daily_kpi') }}
group by date_day
having count(*) > 1

union all
select 'row count', concat('daily_kpi ', cast(r.n as string), ' rows, dim_date ', cast(d.n as string))
from (select count(*) as n from {{ ref('daily_kpi') }}) as r
cross join (select count(*) as n from {{ ref('dim_date') }}) as d
where r.n != d.n

union all
-- every kpi in the seed must be one that daily_kpi pivots (a new kpi would be dropped silently)
select kpi_name, 'kpi in kpi_targets is not a column of daily_kpi'
from (select distinct kpi_name from {{ ref('kpi_targets') }})
where kpi_name not in ('abandon_rate', 'sla_20s', 'aht_sec', 'csat', 'callback_rate', 'occupancy')

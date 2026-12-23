-- dim_date has every day of the data range once, and every holiday falls inside it. 0 rows = pass.
with expected as (

    select day
    from unnest(
        generate_date_array(date '{{ var("data_start_date") }}', date '{{ var("data_end_date") }}')
    ) as day

)

select 'day missing in dim_date' as problem, cast(e.day as string) as detail
from expected as e
left join {{ ref('dim_date') }} as d on e.day = d.date_day
where d.date_day is null

union all

select 'day outside the data range', cast(date_day as string)
from {{ ref('dim_date') }}
where date_day not between date '{{ var("data_start_date") }}' and date '{{ var("data_end_date") }}'

union all

select 'holiday not in dim_date', cast(h.`date` as string)
from {{ ref('holidays') }} as h
left join {{ ref('dim_date') }} as d on h.`date` = d.date_day
where d.date_day is null

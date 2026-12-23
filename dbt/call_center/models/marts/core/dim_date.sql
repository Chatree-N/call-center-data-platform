-- 1 row = 1 day of the data range. Weeks start on Monday (ISO).
with days as (

    select date_day
    from unnest(
        generate_date_array(
            date '{{ var("data_start_date") }}',
            date '{{ var("data_end_date") }}'
        )
    ) as date_day

)

select
    d.date_day,
    extract(year from d.date_day) as year,
    extract(month from d.date_day) as month,
    format_date('%B', d.date_day) as month_name,
    extract(day from d.date_day) as day_of_month,
    -- 1 = Monday ... 7 = Sunday
    mod(extract(dayofweek from d.date_day) + 5, 7) + 1 as day_of_week,
    format_date('%A', d.date_day) as day_name,
    date_trunc(d.date_day, isoweek) as week_start_date,
    extract(dayofweek from d.date_day) in (1, 7) as is_weekend,
    h.holiday_name is not null as is_holiday,
    h.holiday_name
from days as d
left join {{ ref('holidays') }} as h on d.date_day = h.`date`

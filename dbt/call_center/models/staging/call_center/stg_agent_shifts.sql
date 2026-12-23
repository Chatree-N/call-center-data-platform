-- 1 row = 1 agent on 1 day
with source as (

    select
        shift_date,
        agent_id,
        shift_start,
        shift_end,
        break_min,
        _partitiondate as file_date
    from {{ source('raw', 'agent_shifts') }}

),

renamed as (

    select
        concat(cast(shift_date as string), '-', agent_id) as shift_id,
        file_date,
        shift_date,
        agent_id,
        datetime(shift_date, parse_time('%H:%M', shift_start)) as shift_start_at,
        datetime(shift_date, parse_time('%H:%M', shift_end)) as shift_end_at,
        break_min
    from source

)

select
    *,
    datetime_diff(shift_end_at, shift_start_at, minute) as scheduled_min,
    datetime_diff(shift_end_at, shift_start_at, minute) - break_min as available_min
from renamed

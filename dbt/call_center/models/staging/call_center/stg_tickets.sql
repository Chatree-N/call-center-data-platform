-- 1 row = 1 ticket. Dates arrive in 3 formats and are parsed here.
-- Status and closed_* are the values at the end of the data range (2026-11-30).
with source as (

    select
        ticket_id,
        `date` as ticket_date_raw,
        customer_phone,
        service_type,
        category_name,
        auth_level,
        created_time,
        closed_date,
        closed_time,
        status,
        priority,
        is_escalated,
        agent_name,
        _partitiondate as file_date
    from {{ source('raw', 'tickets') }}

),

renamed as (

    select
        ticket_id,
        file_date,
        {{ parse_mixed_date('ticket_date_raw') }} as ticket_date,
        datetime(
            {{ parse_mixed_date('ticket_date_raw') }},
            safe.parse_time('%H:%M:%S', created_time)
        ) as created_at,
        datetime(
            {{ parse_mixed_date('closed_date') }},
            safe.parse_time('%H:%M:%S', nullif(trim(closed_time), ''))
        ) as closed_at,
        {{ hash_phone('customer_phone') }} as customer_phone_hash,
        service_type,
        category_name,
        auth_level,
        status,
        priority,
        safe_cast(is_escalated as bool) as is_escalated,
        agent_name
    from source

)

select * from renamed

-- 1 row = 1 call leg. call_date exists only on the first leg of a call, so the
-- day of every leg comes from the ingestion-time partition (_PARTITIONDATE).
with source as (

    select
        row_no,
        direction,
        call_date,
        call_time,
        caller_id,
        destination,
        status,
        ringing,
        talking,
        _partitiondate as file_date
    from {{ source('raw', 'call_logs') }}

),

classified as (

    select
        *,
        case
            when lower(direction) = 'outbound' then 'outbound'
            when lower(destination) like 'ivr%' then 'ivr'
            when lower(destination) like '%queue%' then 'queue'
            else 'agent'
        end as leg_type
    from source

),

renamed as (

    select
        row_no,
        file_date,
        lower(direction) as direction,
        call_date is not null as is_first_leg,
        call_date,
        datetime(file_date, call_time) as leg_started_at,
        datetime_add(datetime(file_date, call_time), interval (ringing + talking) second) as leg_ended_at,
        leg_type,
        -- agent legs: inbound destination is the extension, outbound caller_id is the extension
        case
            when leg_type = 'agent' then destination
            when leg_type = 'outbound' then caller_id
        end as agent_extension,
        {{ hash_phone("if(lower(direction) = 'outbound', destination, caller_id)") }} as customer_phone_hash,
        lower(status) as status_clean,
        ringing as ringing_sec,
        talking as talking_sec
    from classified

)

select * from renamed

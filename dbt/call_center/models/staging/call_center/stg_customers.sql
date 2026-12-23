-- 1 row = 1 customer. Name and phone are removed here; only the phone hash stays.
with source as (

    select
        customer_id,
        phone,
        customer_type,
        segment,
        province,
        signup_date
    from {{ source('raw', 'customers') }}

),

renamed as (

    select
        customer_id,
        {{ hash_phone('phone') }} as customer_phone_hash,
        customer_type,
        segment,
        province,
        signup_date
    from source

)

select * from renamed

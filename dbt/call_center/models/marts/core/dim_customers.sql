-- 1 row = 1 customer. No name, phone or hash.
select
    customer_id,
    customer_type,
    segment,
    province,
    signup_date,
    signup_date >= date '{{ var("data_start_date") }}' as is_new_customer
from {{ ref('stg_customers') }}

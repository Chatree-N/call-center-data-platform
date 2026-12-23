-- No call or ticket may happen before the customer signed up. 0 rows = pass.
select 'call' as record_type, l.call_id as record_id
from {{ ref('int_call_legs__sessionized') }} as l
inner join {{ ref('stg_customers') }} as c on l.customer_id = c.customer_id
where l.is_first_leg and l.call_date < c.signup_date

union all

select 'ticket', t.ticket_id
from {{ ref('stg_tickets') }} as t
inner join {{ ref('stg_customers') }} as c on t.customer_phone_hash = c.customer_phone_hash
where t.ticket_date < c.signup_date

-- Closed matches the closing time, a ticket closes after it opens, and an open ticket has no
-- closing fields. 0 rows = pass.
select ticket_id, 'is_closed and closed_at disagree' as problem
from {{ ref('fct_tickets') }}
where is_closed != (closed_at is not null)

union all

select ticket_id, 'closed before or when opened'
from {{ ref('fct_tickets') }}
where is_closed and (closed_at <= created_at or resolution_min <= 0)

union all

select ticket_id, 'open ticket has closing fields'
from {{ ref('fct_tickets') }}
where not is_closed and (closed_date is not null or resolution_min is not null)

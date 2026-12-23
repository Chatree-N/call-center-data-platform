-- A ticket is Closed exactly when it has a closing time, and it closes after it opens.
-- Returns the rows that break this; 0 rows = pass.
select ticket_id
from {{ ref('stg_tickets') }}
where (status = 'Closed') != (closed_at is not null)
   or closed_at <= created_at

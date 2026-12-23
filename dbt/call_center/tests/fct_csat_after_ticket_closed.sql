-- A response belongs to a closed ticket, comes after it closed and is not after the data range.
-- 0 rows = pass.
select c.survey_id, 'ticket not found' as problem
from {{ ref('fct_csat') }} as c
left join {{ ref('fct_tickets') }} as t on c.ticket_id = t.ticket_id
where t.ticket_id is null

union all

select c.survey_id, 'ticket is not closed'
from {{ ref('fct_csat') }} as c
inner join {{ ref('fct_tickets') }} as t on c.ticket_id = t.ticket_id
where not t.is_closed

union all

select c.survey_id, 'response is not after the ticket closed'
from {{ ref('fct_csat') }} as c
inner join {{ ref('fct_tickets') }} as t on c.ticket_id = t.ticket_id
where c.responded_at <= t.closed_at

union all

select survey_id, 'response is after the data range'
from {{ ref('fct_csat') }}
where response_date > date '{{ var("data_end_date") }}'

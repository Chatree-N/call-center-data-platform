-- Tickets are counted on the call, so the total must equal the matched tickets, and each call
-- must count exactly the tickets that point to it. 0 rows = pass.
select 'all' as record_id, 'sum(ticket_count) differs from matched tickets' as problem
from (
    select
        (select coalesce(sum(ticket_count), 0) from {{ ref('fct_calls') }}) as counted_on_calls,
        (select countif(is_matched) from {{ ref('fct_tickets') }}) as matched_tickets
)
where counted_on_calls != matched_tickets

union all

select c.call_id, 'ticket_count differs from tickets pointing to the call'
from {{ ref('fct_calls') }} as c
left join (
    select matched_call_id, count(*) as tickets
    from {{ ref('fct_tickets') }}
    where is_matched
    group by matched_call_id
) as t on c.call_id = t.matched_call_id
where c.ticket_count != coalesce(t.tickets, 0)

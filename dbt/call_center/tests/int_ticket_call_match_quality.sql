{{ config(severity='warn') }}
-- Quality of the ticket to call match. Some tickets have no call by design (about 3%), a
-- customer can open two tickets in one call, and a repeat caller can make the match pick the
-- other call, so small rates are expected. Returns a row for each limit that is broken.
with tickets as (

    select
        count(*) as tickets,
        countif(is_matched) as matched,
        countif(is_matched and not agent_name_matches_call) as agent_mismatch
    from {{ ref('int_tickets__matched_to_calls') }}

),

calls as (

    select
        count(*) as matched_calls,
        countif(tickets_per_call > 1) as calls_with_many_tickets
    from (
        select matched_call_id, count(*) as tickets_per_call
        from {{ ref('int_tickets__matched_to_calls') }}
        where is_matched
        group by matched_call_id
    )

),

stats as (

    select * from tickets cross join calls

)

select 'match rate outside 95-99%' as problem, safe_divide(matched, tickets) as value
from stats
where safe_divide(matched, tickets) not between 0.95 and 0.99

union all

select 'agent name differs on more than 0.1% of matched tickets', safe_divide(agent_mismatch, matched)
from stats
where safe_divide(agent_mismatch, matched) > 0.001

union all

select 'more than 0.1% of matched calls have several tickets', safe_divide(calls_with_many_tickets, matched_calls)
from stats
where safe_divide(calls_with_many_tickets, matched_calls) > 0.001

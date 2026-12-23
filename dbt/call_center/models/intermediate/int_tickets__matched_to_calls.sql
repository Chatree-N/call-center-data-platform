-- 1 row = 1 ticket. Tickets have no key to call logs, so a ticket is matched to an answered
-- inbound call of the same customer (phone hash) when it opens between the start of the agent
-- leg and the end of the call + ticket_match_window_min. If several calls fit (the customer
-- called again), the call whose agent leg started last before the ticket is used.
with tickets as (

    select
        ticket_id,
        customer_phone_hash,
        created_at,
        agent_name
    from {{ ref('stg_tickets') }}

),

answered_calls as (

    select
        l.call_id,
        l.agent_id,
        a.agent_name,
        l.customer_phone_hash,
        l.leg_started_at as agent_leg_started_at,
        l.leg_ended_at as call_ended_at
    from {{ ref('int_call_legs__sessionized') }} as l
    inner join {{ ref('stg_agents') }} as a on l.agent_id = a.agent_id
    where l.direction = 'inbound'
      and l.is_answered_agent_leg

),

candidates as (

    select
        t.ticket_id,
        t.created_at,
        c.call_id,
        c.agent_id,
        c.agent_name,
        c.agent_leg_started_at,
        row_number() over (
            partition by t.ticket_id
            order by c.agent_leg_started_at desc, c.call_id
        ) as candidate_rank
    from tickets as t
    inner join answered_calls as c
        on t.customer_phone_hash = c.customer_phone_hash
        and t.created_at >= c.agent_leg_started_at
        and t.created_at <= datetime_add(
            c.call_ended_at, interval {{ var('ticket_match_window_min') }} minute
        )

),

best_match as (

    select * from candidates where candidate_rank = 1

)

select
    t.ticket_id,
    b.call_id is not null as is_matched,
    b.call_id as matched_call_id,
    b.agent_id as matched_agent_id,
    datetime_diff(t.created_at, b.agent_leg_started_at, second) as match_gap_sec,
    b.agent_name = t.agent_name as agent_name_matches_call
from tickets as t
left join best_match as b on t.ticket_id = b.ticket_id

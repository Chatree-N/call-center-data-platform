-- 1 row = 1 call leg. Adds the call each leg belongs to.
-- call_date exists only on the first leg of a call and row_no is continuous over the
-- whole data range, so every leg takes the row_no of the latest first leg before it.
with legs as (

    select
        row_no,
        file_date,
        direction,
        is_first_leg,
        leg_started_at,
        leg_ended_at,
        leg_type,
        agent_extension,
        customer_phone_hash,
        status_clean,
        ringing_sec,
        talking_sec,
        last_value(if(is_first_leg, row_no, null) ignore nulls) over (
            order by row_no
            rows between unbounded preceding and current row
        ) as call_first_row_no
    from {{ ref('stg_call_logs') }}

),

numbered as (

    select
        *,
        row_number() over (partition by call_first_row_no order by row_no) as leg_seq,
        min(leg_started_at) over (partition by call_first_row_no) as call_started_at,
        if(
            leg_type = 'agent',
            row_number() over (partition by call_first_row_no, leg_type order by row_no),
            null
        ) as agent_attempt
    from legs

)

select
    format('CL%06d', n.call_first_row_no) as call_id,
    format('CL%06d-%d', n.call_first_row_no, n.leg_seq) as call_leg_id,
    n.leg_seq,
    n.row_no,
    n.file_date as call_date,
    n.call_started_at,
    n.direction,
    n.is_first_leg,
    n.leg_type,
    n.leg_started_at,
    n.leg_ended_at,
    n.status_clean,
    n.ringing_sec,
    n.talking_sec,
    a.agent_id,
    n.agent_attempt,
    -- the agent who really took the call (1 per answered call, always the last leg)
    n.leg_type = 'agent' and n.status_clean = 'answered' as is_answered_agent_leg,
    c.customer_id,
    n.customer_phone_hash
from numbered as n
left join {{ ref('stg_agents') }} as a on n.agent_extension = a.extension
left join {{ ref('stg_customers') }} as c on n.customer_phone_hash = c.customer_phone_hash

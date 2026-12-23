-- A matched ticket has a call and opens after the agent leg started. 0 rows = pass.
select ticket_id
from {{ ref('int_tickets__matched_to_calls') }}
where is_matched != (matched_call_id is not null)
   or (is_matched and match_gap_sec < 0)

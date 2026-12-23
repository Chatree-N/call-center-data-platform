-- The ingestion-time partition must agree with the date inside each row.
-- Returns the rows that disagree; 0 rows = pass.
select 'call_logs' as source_table, cast(row_no as string) as record_id
from {{ ref('stg_call_logs') }}
where is_first_leg and call_date != file_date

union all

select 'tickets', ticket_id
from {{ ref('stg_tickets') }}
where ticket_date != file_date

union all

select 'agent_shifts', shift_id
from {{ ref('stg_agent_shifts') }}
where shift_date != file_date

union all

select 'csat_surveys', survey_id
from {{ ref('stg_csat_surveys') }}
where date(responded_at) != file_date

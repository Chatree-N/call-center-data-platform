-- 1 row = 1 CSAT response
select
    survey_id,
    ticket_id,
    score,
    responded_at,
    _partitiondate as file_date
from {{ source('raw', 'csat_surveys') }}

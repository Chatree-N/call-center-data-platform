-- 1 row = 1 agent
select
    agent_id,
    agent_name,
    extension,
    team,
    hire_date
from {{ source('raw', 'agents') }}

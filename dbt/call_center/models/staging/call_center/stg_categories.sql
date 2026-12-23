-- 1 row = 1 ticket category
select
    category_id,
    category_name,
    category_group
from {{ source('raw', 'categories') }}

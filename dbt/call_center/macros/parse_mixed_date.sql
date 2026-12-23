{#- Ticket dates come as 2026-09-01, 01/09/2026 or 1-Sep-2026 (day first, never month first).
    Empty text gives NULL. A single digit day is padded so the %d format always matches. -#}
{% macro parse_mixed_date(column) -%}
{%- set text = "nullif(trim(" ~ column ~ "), '')" -%}
{%- set padded = "if(regexp_contains(" ~ text ~ ", '^[0-9]-'), concat('0', " ~ text ~ "), " ~ text ~ ")" -%}
coalesce(
    safe.parse_date('%Y-%m-%d', {{ padded }}),
    safe.parse_date('%d/%m/%Y', {{ padded }}),
    safe.parse_date('%d-%b-%Y', {{ padded }})
)
{%- endmacro %}

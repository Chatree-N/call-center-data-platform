{#- Phone numbers arrive as 0101234567, 010-123-4567, 010 123 4567, +66101234567 or 101234567.
    Returns the 10 digit form with the leading 0. -#}
{% macro normalize_phone(column) -%}
{%- set digits = "regexp_replace(cast(" ~ column ~ " as string), '[^0-9]', '')" -%}
case
    when length({{ digits }}) = 11 and starts_with({{ digits }}, '66') then concat('0', substr({{ digits }}, 3))
    when length({{ digits }}) = 9 then concat('0', {{ digits }})
    else {{ digits }}
end
{%- endmacro %}

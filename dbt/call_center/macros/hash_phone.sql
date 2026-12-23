{#- Hash of the normalized phone number, used to join calls, tickets and customers
    without keeping the number. The salt comes from the DBT_PHONE_SALT environment
    variable only. Note: it still appears in compiled SQL and view definitions, so this
    is practice for anonymization, not strong protection. -#}
{% macro hash_phone(column) -%}
to_hex(sha256(concat('{{ env_var("DBT_PHONE_SALT") }}', {{ normalize_phone(column) }})))
{%- endmacro %}

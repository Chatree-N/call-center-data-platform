{#- KPI formulas, written once. Every ratio is a total divided by a total, never an average of
    daily percentages (the KPI definitions are in README.md). safe_divide returns NULL when the denominator is 0 or
    NULL, so an hour without calls shows no rate instead of 0%. In Data Studio use
    SUM(numerator) / SUM(denominator) with the same columns. -#}
{% macro kpi_rate(numerator, denominator) -%}
safe_divide({{ numerator }}, {{ denominator }})
{%- endmacro %}

{# abandoned / incoming #}
{% macro abandon_rate(abandoned, incoming) -%}
{{ kpi_rate(abandoned, incoming) }}
{%- endmacro %}

{# answered by an agent within the SLA seconds / incoming #}
{% macro sla_rate(answered_within_sla, incoming) -%}
{{ kpi_rate(answered_within_sla, incoming) }}
{%- endmacro %}

{# talk time of answered inbound calls / answered inbound calls #}
{% macro aht_sec(talk_sec_answered, answered) -%}
{{ kpi_rate(talk_sec_answered, answered) }}
{%- endmacro %}

{# abandoned calls with a callback / abandoned calls #}
{% macro callback_rate(callbacks_made, abandoned) -%}
{{ kpi_rate(callbacks_made, abandoned) }}
{%- endmacro %}

{# agent talk time / (shift time - break), approximate: no hold or wrap-up data #}
{% macro occupancy(agent_talk_sec, available_sec) -%}
{{ kpi_rate(agent_talk_sec, available_sec) }}
{%- endmacro %}

{# sum of scores / number of responses #}
{% macro csat_avg(csat_score_sum, csat_responses) -%}
{{ kpi_rate(csat_score_sum, csat_responses) }}
{%- endmacro %}

{# incoming calls per agent on shift in the hour #}
{% macro calls_per_agent(incoming, agents_on_shift) -%}
{{ kpi_rate(incoming, agents_on_shift) }}
{%- endmacro %}

{# escalated tickets / created tickets #}
{% macro escalation_rate(tickets_escalated, tickets_created) -%}
{{ kpi_rate(tickets_escalated, tickets_created) }}
{%- endmacro %}

{# closed tickets / created tickets (closed by the end of the data range) #}
{% macro closed_rate(tickets_closed, tickets_created) -%}
{{ kpi_rate(tickets_closed, tickets_created) }}
{%- endmacro %}

{# total minutes to close / closed tickets, in hours #}
{% macro avg_resolution_hours(resolution_min_sum, tickets_closed) -%}
{{ kpi_rate(resolution_min_sum, '(' ~ tickets_closed ~ ') * 60') }}
{%- endmacro %}

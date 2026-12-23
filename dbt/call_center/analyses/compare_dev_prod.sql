-- Compare every model of the current target with the same model in another set of datasets.
-- Run with the current target = prod and compare_schema = the dev schema:
--   dbt show -t prod -s compare_dev_prod --vars '{compare_schema: dbt_dev}' --output json --limit 30
-- One row per model:
--   rows_dev, rows_prod  row counts
--   only_in_dev          rows of dev that are not in prod (EXCEPT DISTINCT, all columns)
--   only_in_prod         rows of prod that are not in dev
--   float_diffs          for each FLOAT64 column whose sum or max differs: dev - prod, not rounded.
--                        Empty when no FLOAT64 column differs.
-- Expected when both targets were built from the same code and data: row counts equal,
-- only_in_* = 0, float_diffs empty. A difference is reported as it is, never rounded away.
-- Project and dataset names come from the dbt graph and the target, none is written here.
{% if execute %}
{% set compare_schema = var('compare_schema', none) %}
{% if compare_schema is none %}
    {{ exceptions.raise_compiler_error("Pass --vars '{compare_schema: <dev schema>}'") }}
{% endif %}
{% set models = graph.nodes.values() | selectattr('resource_type', 'equalto', 'model') | sort(attribute='name') | list %}

{% for node in models %}
    {% set prod_rel = api.Relation.create(database=node.database, schema=node.schema, identifier=node.alias) %}
    {% set dev_rel = api.Relation.create(database=node.database, schema=compare_schema ~ '_' ~ node.config.schema, identifier=node.alias) %}
    {% set float_cols = [] %}
    {% for col in adapter.get_columns_in_relation(prod_rel) %}
        {% if col.dtype | upper == 'FLOAT64' %}{% do float_cols.append(col.name) %}{% endif %}
    {% endfor %}

    {{ 'union all' if not loop.first }}
    select
        '{{ node.name }}' as model,
        d.n as rows_dev,
        p.n as rows_prod,
        (select count(*) from (select * from {{ dev_rel }} except distinct select * from {{ prod_rel }})) as only_in_dev,
        (select count(*) from (select * from {{ prod_rel }} except distinct select * from {{ dev_rel }})) as only_in_prod,
        {% if float_cols %}
        array_to_string([
            {% for c in float_cols %}
            if(d.s{{ loop.index }} is distinct from p.s{{ loop.index }} or d.x{{ loop.index }} is distinct from p.x{{ loop.index }},
               format('%s: sum_diff=%.17g max_diff=%.17g', '{{ c }}', d.s{{ loop.index }} - p.s{{ loop.index }}, d.x{{ loop.index }} - p.x{{ loop.index }}),
               null){{ ',' if not loop.last }}
            {% endfor %}
        ], '; ') as float_diffs
        {% else %}
        cast(null as string) as float_diffs
        {% endif %}
    from (
        select count(*) as n
        {% for c in float_cols %}, ifnull(sum(`{{ c }}`), 0) as s{{ loop.index }}, ifnull(max(`{{ c }}`), 0) as x{{ loop.index }}{% endfor %}
        from {{ dev_rel }}
    ) as d
    cross join (
        select count(*) as n
        {% for c in float_cols %}, ifnull(sum(`{{ c }}`), 0) as s{{ loop.index }}, ifnull(max(`{{ c }}`), 0) as x{{ loop.index }}{% endfor %}
        from {{ prod_rel }}
    ) as p
{% endfor %}
{% else %}
select 1
{% endif %}

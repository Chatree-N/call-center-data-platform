# Data model (dbt)

Galaxy schema (also called fact constellation): four fact tables share the dimensions `dim_date`, `dim_agents`,
`dim_customers` and `dim_categories`. `dim_customers` has no name, phone or phone hash.

## Relationships

```mermaid
erDiagram
    dim_date {
        date date_day PK
        string day_name
        date week_start_date
        boolean is_weekend
        boolean is_holiday
    }
    dim_agents {
        string agent_id PK
        string agent_name
        string extension
        string team
    }
    dim_customers {
        string customer_id PK
        string customer_type
        string segment
        string province
        date signup_date
    }
    dim_categories {
        string category_id PK
        string category_name
        string category_group
    }
    fct_calls {
        string call_id PK
        date call_date FK
        string customer_id FK
        string answered_agent_id FK
        string caller_agent_id FK
        string first_callback_call_id FK
        string direction
        boolean is_answered
        boolean is_abandoned
    }
    fct_tickets {
        string ticket_id PK
        date ticket_date FK
        string customer_id FK
        string agent_id FK
        string category_id FK
        string matched_call_id FK
        boolean is_closed
        boolean is_escalated
    }
    fct_csat {
        string survey_id PK
        string ticket_id FK
        date response_date FK
        string agent_id FK
        string category_id FK
        string customer_id FK
        int score
    }
    fct_agent_shifts {
        string shift_id PK
        date shift_date FK
        string agent_id FK
        int available_min
        int talk_sec
    }
    dim_date ||--o{ fct_calls : call_date
    dim_customers ||--o{ fct_calls : customer_id
    dim_agents ||--o{ fct_calls : "answered_agent_id, caller_agent_id"
    fct_calls |o--o{ fct_calls : first_callback_call_id
    dim_date ||--o{ fct_tickets : ticket_date
    dim_customers ||--o{ fct_tickets : customer_id
    dim_agents ||--o{ fct_tickets : agent_id
    dim_categories ||--o{ fct_tickets : category_id
    fct_calls |o--o{ fct_tickets : matched_call_id
    fct_tickets ||--o| fct_csat : ticket_id
    dim_date ||--o{ fct_csat : response_date
    dim_agents ||--o{ fct_csat : agent_id
    dim_categories ||--o{ fct_csat : category_id
    dim_customers ||--o{ fct_csat : customer_id
    dim_date ||--o{ fct_agent_shifts : shift_date
    dim_agents ||--o{ fct_agent_shifts : agent_id
```

Only the key columns and a few measures are drawn. `matched_call_id` and `first_callback_call_id` can be empty
(not every ticket is matched to a call, not every abandoned call gets a callback). One CSAT response belongs to one ticket.
The five report tables (see Reports below) are built from these facts and are not drawn.

| Fact | Keys |
|---|---|
| fct_calls | call_date -> dim_date, customer_id -> dim_customers, answered_agent_id and caller_agent_id -> dim_agents, first_callback_call_id -> fct_calls |
| fct_tickets | ticket_date -> dim_date, customer_id, agent_id, category_id, matched_call_id -> fct_calls |
| fct_csat | ticket_id -> fct_tickets, agent_id, category_id, customer_id, response_date -> dim_date |
| fct_agent_shifts | agent_id -> dim_agents, shift_date -> dim_date |

## Layers and grain

| Layer | Model | Grain |
|---|---|---|
| staging (view) | stg_call_logs | 1 call leg |
| | stg_tickets, stg_customers, stg_agents, stg_categories, stg_csat_surveys | 1 row per record |
| | stg_agent_shifts | 1 agent per day |
| intermediate (table) | int_call_legs__sessionized | 1 call leg, with call_id |
| | int_tickets__matched_to_calls | 1 ticket |
| marts (table) | dim_customers, dim_agents, dim_categories, dim_date | 1 row per key |
| | fct_calls | 1 call (inbound and outbound) |
| | fct_tickets | 1 ticket |
| | fct_csat | 1 response |
| | fct_agent_shifts | 1 agent per day |
| | daily_kpi | 1 day |
| | interval_volume | 1 day x 1 hour |
| | agent_performance | 1 agent per day |
| | abandoned_callback | 1 abandoned call |
| | category_performance | 1 day x 1 category |

Staging removes customer names and phone numbers and keeps `customer_phone_hash` for joins.
The hash salt is read from the `DBT_PHONE_SALT` environment variable. It is practice for anonymization, not strong
protection: the salt still appears in compiled SQL and view definitions.

Calls: `call_id` is `CL` + the `row_no` of the first leg. `row_no` comes from the source files and is continuous over the
whole data range, so the id is the same every time for the same data. A call whose first agent does not answer has 4 legs
(ivr, queue, unanswered agent, answered agent) and all 4 are kept. The agent who answered is the leg with
`is_answered_agent_leg`.

Tickets and calls have no shared key. A ticket is matched to an answered inbound call of the same customer (phone hash) when
it opens between the start of the agent leg and the end of the call + 15 minutes (`vars.ticket_match_window_min`). If several
calls fit, the one whose agent leg started last before the ticket is used.

## Marts (6c)

**`fct_calls`** (1 call). KPI flags are inbound only: `is_answered`, `is_abandoned` and `is_within_sla_20s` are false for
outbound calls, and `is_connected` covers both directions (an answered inbound call, or an outbound call the customer
picked up). `abandon_stage` is `ivr`, `queue` or `agent_no_answer` (last leg of an abandoned call). `agent_ringing_sec` is the
ringing of the agent who really answered, so the 30 seconds lost on an agent who did not pick up is not counted in SLA. Tickets
are counted per call (`ticket_count`), never joined to the call, so a call cannot be duplicated.

**Callback** is computed once, in `fct_calls`, for each abandoned inbound call: outbound calls to the same customer that start
after the abandoned call ended and within 24 hours (`vars.callback_window_hours`). `callback_made`, `callback_attempts`,
`first_callback_call_id`, `first_callback_at`, `callback_delay_min` and `callback_answered` (any attempt picked up) come from
that. **One outbound call can be the first callback of several abandoned calls** (a customer who was abandoned twice before
being called back), so `first_callback_call_id` is not unique and callbacks must be counted on the abandoned calls, not on
the outbound calls.

**`fct_tickets`** (1 ticket). `customer_id`, `agent_id` and `category_id` are looked up from the dimensions. `status` and
`closed_*` are the values at the end of the data range. `resolution_min` and `is_escalated` feed the Category page.

**`fct_agent_shifts`** (1 agent per day) keeps the parts of occupancy: `talk_sec` (inbound + outbound) and `available_min`
(shift minus break). The ratio `sum(talk_sec) / (sum(available_min) * 60)` is calculated in the reports.

**`fct_csat`** (1 response). Agent and category come from the ticket that was rated, and the response is counted on the day it
was received.

Marts never contain customer names, phone numbers or phone hashes (`marts_have_no_pii_columns` checks the column names of
the marts dataset).

Status: staging (7 models), intermediate (2), dimensions and facts (4 + 4) and the reports (5) are implemented.

## Reports (6d)

Reports are in `models/marts/reports` and feed Data Studio. They hold **totals as columns** and the rates last. The rate
formulas are written once in `macros/kpi.sql` (`safe_divide`, so a rate is empty when its denominator is 0).
No report has a customer name, phone or phone hash (`marts_have_no_pii_columns` checks the whole marts dataset).

| Report | Grain | Rows | Page |
|---|---|---|---|
| daily_kpi | 1 day | 91 | Overview |
| interval_volume | 1 day x 1 hour (08-19) | 1,092 | Interval |
| agent_performance | 1 agent per day with any activity | 545 | Agent |
| abandoned_callback | 1 abandoned inbound call | 1,584 | Callback |
| category_performance | 1 day x 1 category | 1,001 | Category |

### Rates in Data Studio
For any period (week, month, filter) compute the rate from sums of the columns, never average the daily rates.
(Abandon rate over the whole range: 12.19% from sums, 11.67% as the mean of daily rates.)

| KPI | Data Studio formula |
|---|---|
| abandon rate | SUM(abandoned) / SUM(incoming) |
| SLA 20s | SUM(answered_within_sla) / SUM(incoming) |
| AHT (s) | SUM(talk_sec_answered) / SUM(answered) |
| callback rate | SUM(callbacks_made) / SUM(abandoned) |
| occupancy | SUM(agent_talk_sec) / SUM(available_sec) |
| CSAT | SUM(csat_score_sum) / SUM(csat_responses), show SUM(csat_responses) beside it |

On `agent_performance` use `inbound_talk_sec` / `calls_answered` for AHT. On `interval_volume` use `abandoned`, `incoming`,
`answered_within_sla`. On `category_performance` use `tickets_escalated`, `tickets_closed`, `tickets_created` and
`resolution_min_sum` / (`tickets_closed` x 60).

### Notes
- `daily_kpi` targets come from the `kpi_targets` seed: the latest row with `effective_from` on or before the day (one row per
  day, so a new target row does not duplicate days).
- `interval_volume` has every day x hour even with no calls (11 cells have 0 incoming). `agents_on_shift` counts agents whose
  shift covers the whole hour and does not subtract breaks.
- `agent_performance` has a row for every agent-day with a shift, call, ticket or CSAT response. 146 agent-days have no shift
  (tickets and CSAT fall on them): `available_sec` is 0 and `occupancy` is empty there. AHT is inbound only; occupancy uses
  inbound + outbound talk time and is an approximation (no hold or wrap-up data).
- `abandoned_callback`: one outbound call can be the first callback of several abandoned calls of the same customer.
  `is_callback_window_complete` is false for 14 calls on 2026-11-30 whose 24 hours run past the end of the data. The callback rate
  is not adjusted for them; filter on the flag if needed.
- `category_performance` has no CSAT. Tickets still open at the end of the data are not in the average resolution time, so the
  latest days look faster than they are (`tickets_open` shows how many are missing).
- `tests/kpi_acceptance_values.sql` holds reference KPI values from `generator/validate.py` on seed 42. They are only valid for that
  data: if the generator or seed changes, take new values from validate.py.


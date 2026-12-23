# Dashboard map (Data Studio, step 8)

แมปแต่ละหน้าของ dashboard กับ report ใน dbt (dataset `call_center_dbt_marts` ของ target prod)
โครงนี้เริ่มจาก 4 หน้า (Overview, Interval, Agent, Category และ Callback) และ mockup ของ Fluke

## กติกาที่ใช้ทุกหน้า
- **ทุก rate ใน Data Studio ต้องเป็น calculated field แบบ SUM(ตัวตั้ง) / SUM(ตัวหาร)** ห้ามใช้คอลัมน์ rate สำเร็จรูปมา AVERAGE
  เพราะ scorecard, ตารางสรุปและการกรองช่วงเวลาจะเฉลี่ยเปอร์เซ็นต์รายวัน (abandon ทั้งช่วงถูกต้อง 12.19% แต่เฉลี่ยรายวันได้ 11.67%)
- คอลัมน์ rate ในตาราง (`abandon_rate` ฯลฯ) ใช้ได้เฉพาะกรณีที่ 1 แถวคือ 1 หน่วยที่แสดงจริง เช่น กราฟรายวันของ `daily_kpi`
- Scorecard แสดงลูกศรเทียบช่วงก่อนหน้า ใช้ comparison date range ของ Data Studio (เช่น ช่วงก่อนหน้า) กับ calculated field แบบ SUM/SUM เดิม ไม่ต้องมีคอลัมน์เพิ่มใน dbt
- ตัวหาร 0 ให้ rate ว่าง ไม่ใช่ 0% ใน Data Studio ใช้ `SAFE_DIVIDE` ไม่ได้ ให้ใช้ `CASE WHEN SUM(ตัวหาร) = 0 THEN NULL ELSE ... END`
- แสดงจำนวนผู้ตอบ (`csat_responses`) คู่กับ CSAT เสมอ
- ไม่มีชื่อหรือเบอร์ลูกค้าในทุก report (`customer_id` เป็นรหัสเท่านั้น)

## สูตร (calculated field)
| ชื่อ field | สูตร | ใช้กับ report |
|---|---|---|
| Abandon rate | SUM(abandoned) / SUM(incoming) | daily_kpi, interval_volume |
| SLA 20s | SUM(answered_within_sla) / SUM(incoming) | daily_kpi, interval_volume |
| AHT (วินาที) | SUM(talk_sec_answered) / SUM(answered) | daily_kpi |
| AHT ของ agent | SUM(inbound_talk_sec) / SUM(calls_answered) | agent_performance |
| Callback rate | SUM(callbacks_made) / SUM(abandoned) | daily_kpi |
| Occupancy | SUM(agent_talk_sec) / SUM(available_sec) | daily_kpi, agent_performance |
| CSAT | SUM(csat_score_sum) / SUM(csat_responses) | daily_kpi, agent_performance |
| Calls per agent | SUM(incoming) / SUM(agents_on_shift) | interval_volume |
| Escalation rate | SUM(tickets_escalated) / SUM(tickets_created) | category_performance |
| Closed rate | SUM(tickets_closed) / SUM(tickets_created) | category_performance |
| Avg resolution (ชม.) | SUM(resolution_min_sum) / (SUM(tickets_closed) * 60) | category_performance |

## หน้า 1: Overview
Report: `daily_kpi` (1 แถว = 1 วัน) | ตัวกรอง: `date_day`, `is_weekend`, `is_holiday`

| ส่วนแสดง | คอลัมน์ที่ใช้ | ตัวตั้ง / ตัวหาร | เป้า |
|---|---|---|---|
| Scorecard: Incoming | `incoming` | SUM | - |
| Scorecard: Answered | `answered` | SUM | - |
| Scorecard: Abandon rate | `abandoned`, `incoming` | SUM(abandoned) / SUM(incoming) | `target_abandon_rate` |
| Scorecard: SLA 20s | `answered_within_sla`, `incoming` | SUM(answered_within_sla) / SUM(incoming) | `target_sla_20s` |
| Scorecard: AHT | `talk_sec_answered`, `answered` | SUM(talk_sec_answered) / SUM(answered) | `target_aht_sec` |
| Scorecard: CSAT + ผู้ตอบ | `csat_score_sum`, `csat_responses` | SUM(csat_score_sum) / SUM(csat_responses) | `target_csat` |
| กราฟเส้น: abandon และ SLA รายวัน | `date_day`, ตัวตั้งและตัวหารด้านบน | เหมือน scorecard (1 แถวต่อวันจึงใช้ rate ในตารางได้) | เส้นเป้า |
| กราฟแท่ง: abandon แยกจุดหลุด | `abandoned_ivr`, `abandoned_queue`, `abandoned_agent_no_answer` | SUM | - |
| กราฟสายเข้ารายสัปดาห์ | `week_start_date`, `incoming` | SUM(incoming) แยกตาม `week_start_date` (วันจันทร์ของสัปดาห์) เห็น spike week 2026-11-09 |
| Scorecard: Callback rate, Occupancy | `callbacks_made`/`abandoned`, `agent_talk_sec`/`available_sec` | SUM / SUM | `target_callback_rate`, `target_occupancy` |

เป้า: ค่าเดียวกันทุกวัน (seed `kpi_targets`) ใน scorecard ใช้ MAX(target_...) ไม่ใช่ SUM

## หน้า 2: Interval
Report: `interval_volume` (1 แถว = 1 วัน x 1 ชั่วโมง) | ตัวกรอง: `date_day`, `day_name`, `is_weekend`, `is_holiday`

| ส่วนแสดง | คอลัมน์ที่ใช้ | ตัวตั้ง / ตัวหาร |
|---|---|---|
| Heatmap: ชั่วโมง x วันในสัปดาห์ | `call_hour`, `day_name`, `incoming` | SUM(incoming) (หรือ AVG ต่อวันถ้าเทียบวันที่จำนวนไม่เท่ากัน ให้ระบุในกราฟ) |
| กราฟแท่ง + เส้น: สายเข้ากับ agent ในกะ | `call_hour`, `incoming`, `agents_on_shift` | SUM(incoming) และ SUM(agents_on_shift) (agent-hours) |
| Calls per agent รายชั่วโมง | `incoming`, `agents_on_shift` | SUM(incoming) / SUM(agents_on_shift) |
| Abandon และ SLA แยกชั่วโมง | `abandoned`, `answered_within_sla`, `incoming` | SUM / SUM |
| Spike week (2026-11-09 ถึง 11-15) | `date_day`, `incoming` | ดูด้วยตัวกรองวันที่ |
| เทียบช่วงก่อนหน้ารายชั่วโมง | `call_hour`, `incoming`, `abandoned` | กราฟ `call_hour` ตั้ง comparison date range เป็นช่วงก่อนหน้า (SUM(incoming) และ abandon rate แบบ SUM/SUM ของแต่ละช่วง) |

หมายเหตุ: `agents_on_shift` นับเฉพาะ agent ที่กะครอบคลุมทั้งชั่วโมงและไม่หักเวลาพัก

## หน้า 3: Agent
Report: `agent_performance` (1 แถว = 1 agent ต่อวัน) | ตัวกรอง: `activity_date`, `agent_name`, `team`, `has_shift`

| ส่วนแสดง | คอลัมน์ที่ใช้ | ตัวตั้ง / ตัวหาร |
|---|---|---|
| ตารางต่อ agent: สายที่รับ | `calls_answered` | SUM |
| ตารางต่อ agent: AHT | `inbound_talk_sec`, `calls_answered` | SUM(inbound_talk_sec) / SUM(calls_answered) |
| ตารางต่อ agent: Occupancy | `agent_talk_sec`, `available_sec` | SUM(agent_talk_sec) / SUM(available_sec) (วันที่ไม่มีกะมี available_sec = 0 จึงไม่ถูกนับ) |
| ตารางต่อ agent: Tickets | `tickets_created` | SUM |
| ตารางต่อ agent: CSAT + ผู้ตอบ | `csat_score_sum`, `csat_responses` | SUM / SUM |
| สายออก | `outbound_calls`, `outbound_talk_sec` | SUM |
| กราฟ occupancy รายวันต่อ agent | `activity_date`, `agent_name`, ตัวตั้ง/ตัวหาร occupancy | SUM / SUM |

หมายเหตุ: occupancy เป็นค่าประมาณ (ไม่มีข้อมูล hold และ wrap-up) ถ้ากรอง `has_shift = true` จะเหลือ 399 agent-day และ CSAT ของวันที่ไม่มีกะ (671 คำตอบ) จะหายไป อย่ากรองถ้าต้องการยอดรวมครบ

## หน้า 4: Category และ Callback
### 4a Category
Report: `category_performance` (1 แถว = 1 วันที่เปิด x 1 หมวด) | ตัวกรอง: `date_day`, `category_group`, `category_name`

| ส่วนแสดง | คอลัมน์ที่ใช้ | ตัวตั้ง / ตัวหาร |
|---|---|---|
| Tickets ต่อหมวด | `category_name`, `tickets_created` | SUM |
| Escalation rate ต่อหมวด | `tickets_escalated`, `tickets_created` | SUM / SUM |
| เวลาแก้ไขเฉลี่ยต่อหมวด | `resolution_min_sum`, `tickets_closed` | SUM(resolution_min_sum) / (SUM(tickets_closed) * 60) ชั่วโมง |
| Closed rate และ ticket ที่ยังเปิด | `tickets_closed`, `tickets_open`, `tickets_created` | SUM / SUM |
| ตารางหมวด (Pareto) เรียงจากมากไปน้อยตาม tickets_created มีแถบสีตามค่าและ Cum % | `category_name`, `tickets_created` | Cum % = running sum ของ SUM(tickets_created) ÷ ผลรวมทั้งหมด (ตั้ง Running sum แล้วแสดงเป็น % of total) ต้องเรียง `tickets_created` มาก→น้อยก่อน ไม่ต้องมีคอลัมน์เพิ่มใน dbt |

หมายเหตุ: ticket ที่ยังเปิดเมื่อสิ้นข้อมูลไม่นับในเวลาแก้ไขเฉลี่ย ช่วงท้ายจึงต่ำกว่าจริง ไม่มี CSAT ใน report นี้

### 4b Callback follow-up
Report: `abandoned_callback` (1 แถว = 1 สาย abandoned) | ตัวกรอง: `call_date`, `abandon_stage`, `customer_type`, `segment`, `is_callback_window_complete`

| ส่วนแสดง | คอลัมน์ที่ใช้ | ตัวตั้ง / ตัวหาร |
|---|---|---|
| Scorecard: Abandoned | `call_id` | COUNT |
| Scorecard: Callback rate | `callback_made` | COUNT ที่ `callback_made = true` / COUNT(call_id) |
| Scorecard: ลูกค้ารับสายเมื่อโทรกลับ (**ใช้ตัวนี้เป็นตัวหลักของหน้า 4b**) | `callback_status` | 846 ÷ 1,110 = 76.2% = COUNT ที่ `answered` / COUNT ที่ `callback_made` วัดคุณภาพของการโทรกลับ |
| Scorecard: abandoned ที่ติดต่อลูกค้าได้สำเร็จ (วางคู่กับ callback rate ในหน้า 4b) | `callback_status`, `call_id` | 846 ÷ 1,584 = 53.4% = COUNT ที่ `answered` / COUNT(call_id) วัดว่าสาย abandoned กี่ % ติดต่อกลับได้จริง |
| กราฟแท่ง: ช่วงเวลาที่โทรกลับ | `callback_delay_bucket` | COUNT เรียง `<=30 min`, `30-60 min`, `1-4 h`, `4-24 h`, `no_callback` |
| ตาราง: จุดหลุดกับ callback | `abandon_stage`, `callback_status` | COUNT |
| ตาราง: agent ที่โทรกลับ | `callback_agent_name` | COUNT |

หมายเหตุ: 14 สายวันที่ 2026-11-30 มีหน้าต่าง 24 ชม. เกินข้อมูล ตัวเลข callback rate ไม่ได้ปรับให้ ถ้าต้องการตัดออกให้กรอง `is_callback_window_complete = true`
สายออก 1 สายอาจเป็น callback แรกของหลายสาย abandoned ของลูกค้าคนเดียวกัน
ตัวหารของ "ลูกค้ารับ" มี 2 แบบ ห้ามสลับกัน: ÷ 1,110 (callback ที่โทรแล้ว) คือ 76.2% และ ÷ 1,584 (abandoned ทั้งหมด) คือ 53.4% ต้องติดป้ายบน scorecard ให้ชัดว่าใช้ตัวหารไหน

## ตัวเลขอ้างอิงตอนตรวจ dashboard (seed 42, ทั้งช่วง 2026-09-01 ถึง 11-30)
Incoming 12,998 | Answered 11,414 | Abandon 12.19% | SLA 20s 80.94% | AHT 263.1 วินาที | Callback 70.08% |
Occupancy 28.74% | CSAT 4.08 (2,509 คำตอบ) | Tickets 7,573

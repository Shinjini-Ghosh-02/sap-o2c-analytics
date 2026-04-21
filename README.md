# ZSHINJINI_ALV_O2C — Custom ALV Report: SAP ABAP Capstone Project

**Author:** Shinjini Ghosh  
**University:** Kalinga Institute of Industrial Technology (KIIT)  
**Program:** B.Tech Computer Science and Engineering  
**Roll Number:** 23051380  
**Batch:** 2023–2027  
**Domain:** SAP ABAP Development  

---

## Project: Real ABAP Development Scenario — Custom ALV Report

### Programs Included

| File | Purpose |
|------|---------|
| `ZSHINJINI_ALV_O2C.abap` | Main ALV report — O2C analysis with SLA colour-coding |
| `ZSHINJINI_TEST_DATA.abap` | Pre-run checker — validates table data availability |

---

## How to Load into SAP System

1. Open **SE38** (ABAP Editor)
2. Enter program name `ZSHINJINI_ALV_O2C`, click **Create**
3. Set Type = **Executable Program**, copy-paste the source code
4. **Activate** (Ctrl+F3)
5. Execute with **F8** or via **SA38**

Repeat for `ZSHINJINI_TEST_DATA`.

---

## SAP Tables Used

| Table | Module | Description | Join Key |
|-------|--------|-------------|----------|
| VBAK | SD | Sales Order Header | VBELN (Primary) |
| VBAP | SD | Sales Order Item | VBELN + POSNR |
| LIKP | LE | Delivery Header | VGBEL → VBAK.VBELN |
| VBRK | SD/FI | Billing Header | ZUONR → VBAK.VBELN |

---

## Join Strategy

```
VBAK ─── INNER JOIN ──► VBAP   (valid orders with line items only)
  └────── LEFT JOIN  ──► LIKP   (preserve open/undelivered orders)
  └────── LEFT JOIN  ──► VBRK   (preserve delivered-but-unbilled orders)
```

---

## Selection Screen Parameters

| Field | Default | Description |
|-------|---------|-------------|
| Order Date Range | 01.01.2024 – 31.12.2024 | VBAK.AUDAT filter |
| Sales Organisation | (blank = all) | VBAK.VKORG filter |
| Customer | (blank = all) | VBAK.KUNNR filter |
| Material | (blank = all) | VBAP.MATNR filter |
| SLA Target Days | 7 | On-Time threshold |
| Warning Threshold | 14 | At-Risk upper bound |

---

## ALV Features

- **Row colour coding:** Green (On-Time) / Amber (At Risk) / Red (SLA Breach) / Blue (Open)
- **Column totals** on Revenue (item), Billed Amount, Quantity
- **Sort:** Lead Days descending (worst SLA breaches first)
- **Hotspot drill-down:** Click Sales Order → VA03, Delivery → VL03N, Billing → VF03
- **Layout persistence:** Save/load column layout via variant
- **All toolbar functions:** Sort, Filter, Export to Excel, Print

---

## KPI Summary (printed above ALV grid)

- Total Unique Sales Orders
- Total Delivered / Billed Lines
- Total Order Revenue vs Billed Revenue
- Unbilled AR Exposure
- Average Lead Time (days)
- On-Time Delivery Rate (%)

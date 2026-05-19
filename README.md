# ExamShield Analytics
### Detecting National Exam Paper Leak Patterns using SQL + Power BI

![SQL Server](https://img.shields.io/badge/SQL%20Server-2022+-CC2927?style=flat&logo=microsoftsqlserver&logoColor=white)
![Python](https://img.shields.io/badge/Python-3.11+-3776AB?style=flat&logo=python&logoColor=white)
![Power BI](https://img.shields.io/badge/Power%20BI-Dashboard-F2C811?style=flat&logo=powerbi&logoColor=black)
![Status](https://img.shields.io/badge/Status-Complete-0F6E56?style=flat)

---

## The Problem

India has seen systematic paper leaks across NEET-UG, SSC-CGL, UP-PCS, and BPSC exams.
NEET 2024 affected **24 lakh students**. NEET 2026 is under fresh scrutiny.

Current investigations are **reactive, manual, and slow** — triggered only after results
surface on social media. This project builds an analytics system that proactively flags
anomalies during or immediately after results processing — before the damage spreads.

---

## What This System Detects

| Signal | Method | Query |
|--------|--------|-------|
| Exam centers with abnormally high scores | Z-score vs national average | Query 1 |
| Grace marks awarded to unusual % of students | Deviation from national grace rate | Query 2 |
| High scorers who submitted far too early | Early submission Z-score | Query 3 |
| Coaching institutes with impossible success rates | Top-1000 rank rate multiplier | Query 4 |
| States with sudden year-on-year score spikes | 2025 vs 2026 pivot comparison | Query 5 |
| Complaint → FIR → arrest conversion funnel | Window function ranking | Query 6 |

---

## Tech Stack

| Layer | Tool |
|-------|------|
| Database | SQL Server 2019 (Developer / Express edition) |
| Data generation | Python 3.8+ with `pyodbc` and `faker` |
| Analytics | 6 SQL queries (CTEs, window functions, Z-scores) |
| Visualisation | Power BI Desktop (5-page dashboard) |

---

## Project Structure

```
ExamShield-Analytics/
│
├── sql/
│   ├── 01_schema.sql          ← Database, 9 tables, 14 indexes, 2 views
│   ├── 02_powerbi_views.sql   ← 4 additional views for Power BI pages
│   └── 03_anomaly_queries.sql ← All 6 anomaly detection queries
│
├── python/
│   └── generate_data.py       ← Generates ~39,200 realistic candidates
│                                 with 3 leaked centers planted in the data
│
├── powerbi/
│   ├── theme/
│   │   └── examshield_theme.json  ← Custom Power BI colour theme
│   └── ExamShield_Analytics.pbix  ← .pbix file 
│
├── docs/
│   └── Report.pdf             ← Dashboard/ Screenshots in pdf format
│
├── requirements.txt
| 
├── .gitignore
└── README.md
```

---

## Database Schema

**Star schema — 9 tables across 3 layers:**

```
Dimension tables          Fact tables            Reference
─────────────────         ───────────            ─────────
dim_state                 fact_results           ref_score_baseline
dim_exam_center           fact_complaints
dim_exam
dim_session
dim_coaching
dim_candidate
```

**Key design decisions:**
- `time_taken_minutes` in `fact_results` — records how long each candidate took. Cross-referenced with score to detect prior-paper-access pattern.
- `grace_marks_awarded` per candidate — enables center-level grace fraud detection.
- `ref_score_baseline` — stores historical expected score distribution so Power BI can overlay actual vs expected curves.

---

## Setup Instructions

### Prerequisites
- SQL Server 2022+ (free [Developer](https://www.microsoft.com/en-us/sql-server/sql-server-downloads) or [Express](https://www.microsoft.com/en-us/sql-server/sql-server-downloads) edition)
- SQL Server Management Studio ([SSMS](https://learn.microsoft.com/en-us/sql/ssms/download-sql-server-management-studio-ssms))
- Python 3.11+
- Power BI Desktop (free from [Microsoft Store](https://apps.microsoft.com/store/detail/power-bi-desktop/9NTXR16HNW1T))

### Step 1 — Create the database schema
```
Open SSMS → New Query → Open sql/01_schema.sql → Execute (F5)
```
Expected: 9 tables, 14 indexes, 2 views created in `ExamShieldDB`.

### Step 2 — Install Python dependencies
```bash
pip install pyodbc faker
```

### Step 3 — Configure the connection
Open `python/generate_data.py` and update line 23:
```python
# Windows Authentication (default)
SERVER = 'localhost'               # or 'ARZYA\\SQLEXPRESS' for Express edition

# SQL Server Authentication (if needed)
# Add: UID=your_username;PWD=your_password; and remove Trusted_Connection=yes
```
> **Tip:** Your server name is visible in SSMS on the connection screen.

### Step 4 — Generate sample data
```bash
python python/generate_data.py
```
Expected output includes a leaked center summary:
```
Hazaribagh District Exam Center  | avg=622.7 | time=122min | grace=160
Nalanda Model School             | avg=623.0 | time=122min | grace=163
Sunrise Coaching Exam Hall       | avg=625.4 | time=122min | grace=135
National avg (2026 normal):        avg=272.6 | time=147min | grace=787/20000
```

### Step 5 — Create Power BI views
```
SSMS → New Query → Open sql/02_powerbi_views.sql → Execute
```
Verify 6 views exist in ExamShieldDB.

### Step 6 — Run anomaly queries
```
SSMS → New Query → Open sql/03_anomaly_queries.sql
Run each query block (select + F5)
```

### Step 7 — Open Power BI
1. Open Power BI Desktop
2. **Get Data** → SQL Server → Server: `localhost` → Database: `ExamShieldDB` → Import
3. Select all 6 views (`vw_*`) → Load
4. **View** → Themes → Browse → select `powerbi/theme/examshield_theme.json`
5. Open your `.pbix` file or build the 5 pages from scratch

---

## Data Overview

| Table | Rows | Description |
|-------|------|-------------|
| dim_candidate | 39,200 | Candidates across NEET-UG 2025 & 2026 |
| fact_results | 39,200 | Scores, ranks, time taken, grace marks |
| fact_complaints | 88 | Complaints, FIRs, arrests |
| dim_exam_center | 65 | 62 normal + **3 leaked centers** |
| dim_coaching | 15 | 13 normal + **2 suspicious institutes** |
| ref_score_baseline | 14 | Expected score distribution (7 bands × 2 exams) |

**Planted anomalies (for demonstration):**
- Centers 63, 64, 65 in Bihar & Jharkhand have avg score ~623 vs national ~272
- 38% of students at leaked centers received grace marks (vs 4% nationally)
- 30% of high-scorers at leaked centers submitted in under 95 minutes (3-hr paper)
- Coaching institutes `Pinnacle Medical Academy` and `TopMed Institute` show 5× top-rank multiplier

---

## Power BI Dashboard — 5 Pages

| Page | Visual | Key finding |
|------|--------|-------------|
| National Overview | India map + bar chart | Bihar & Jharkhand spike +130 points YoY |
| Center Risk Matrix | Scatter plot + table | Centers 63–65 at Z-score > 3.0 |
| Score Distribution | Clustered bar chart | 601–720 band unnaturally inflated in 2026 |
| Coaching Radar | Bar chart + table | Two institutes at 5× national success rate |
| FIR Tracker | Funnel + table | 88 complaints → 21 investigated → 11 FIRs → 5 arrests |

---

## SQL Concepts Demonstrated

- **Common Table Expressions (CTEs)** — multi-step aggregation
- **Window functions** — `RANK() OVER`, `PARTITION BY`
- **Statistical anomaly detection** — Z-score using `AVG()` and `STDEV()`
- **CROSS JOIN** — broadcasting national stats to center-level rows
- **PIVOT-style aggregation** — `MAX(CASE WHEN exam_year = 2026 THEN ... END)`
- **NULLIF** — safe division without divide-by-zero errors
- **Views** — pre-computed logic for clean Power BI connections

---

## Real-World Relevance

This project mirrors the analytical approach that could be used by:
- **NTA (National Testing Agency)** — to flag suspicious centers before results are published
- **CBI / STF** — to prioritise which centers to raid based on statistical evidence
- **High Courts** — to support petitions with data-backed anomaly reports

The NEET 2024 scandal (Hazaribagh/Patna pattern) and NEET 2026 concerns
are directly reflected in the data design of this project.

---

## Author

Built as a real-world SQL + Power BI portfolio project.  
Domain: Education analytics · Civic tech · Anti-corruption

```
 █████╗ ██████╗ ██╗   ██╗███╗   ██╗
██╔══██╗██╔══██╗██║   ██║████╗  ██║
███████║██████╔╝██║   ██║██╔██╗ ██║
██╔══██║██╔══██╗██║   ██║██║╚██╗██║
██║  ██║██║  ██║╚██████╔╝██║ ╚████║
╚═╝  ╚═╝╚═╝  ╚═╝ ╚═════╝ ╚═╝  ╚═══╝
```

**Data Analyst · Problem Solver · Builder**

[![GitHub](https://img.shields.io/badge/GitHub-%40arunofficial25-181717?style=for-the-badge&logo=github)](https://github.com/arunofficial25)

_"Because every rank stolen is a future denied."_

</div>


## License

MIT License — free to use, adapt, and share with attribution.

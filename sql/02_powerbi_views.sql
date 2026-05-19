-- ============================================================
--  EXAMSHIELD — Step 5a: Power BI Views
--  Run this in SSMS before opening Power BI.
--  Creates 4 clean views that each Power BI page connects to.
-- ============================================================
USE ExamShieldDB;
GO

-- ── View 3: State year-on-year comparison (Page 1 + Page 3) ──
CREATE OR ALTER VIEW vw_state_yoy AS
WITH yearly AS (
    SELECT
        s.state_name,
        s.region,
        e.exam_year,
        COUNT(fr.candidate_id)                                    AS total_candidates,
        ROUND(AVG(fr.total_score), 2)                             AS avg_score,
        COUNT(CASE WHEN fr.all_india_rank <= 100 THEN 1 END)      AS top_100_count,
        ROUND(AVG(fr.percentile), 2)                              AS avg_percentile
    FROM fact_results fr
    JOIN dim_candidate c ON fr.candidate_id = c.candidate_id
    JOIN dim_state s     ON c.home_state_id  = s.state_id
    JOIN dim_exam e      ON fr.exam_id       = e.exam_id
    WHERE e.exam_name = 'NEET-UG'
    GROUP BY s.state_name, s.region, e.exam_year
),
pivoted AS (
    SELECT
        state_name, region,
        MAX(CASE WHEN exam_year = 2025 THEN avg_score         END) AS avg_2025,
        MAX(CASE WHEN exam_year = 2026 THEN avg_score         END) AS avg_2026,
        MAX(CASE WHEN exam_year = 2025 THEN total_candidates  END) AS candidates_2025,
        MAX(CASE WHEN exam_year = 2026 THEN total_candidates  END) AS candidates_2026,
        MAX(CASE WHEN exam_year = 2025 THEN top_100_count     END) AS top100_2025,
        MAX(CASE WHEN exam_year = 2026 THEN top_100_count     END) AS top100_2026
    FROM yearly
    GROUP BY state_name, region
)
SELECT
    *,
    ROUND(avg_2026 - avg_2025, 2)                                      AS score_delta,
    ROUND(100.0*(avg_2026 - avg_2025) / NULLIF(avg_2025,0), 2)         AS pct_change,
    CASE
        WHEN (avg_2026 - avg_2025) > 20  THEN 'Suspicious Spike'
        WHEN (avg_2026 - avg_2025) > 10  THEN 'Notable Rise'
        WHEN (avg_2026 - avg_2025) < -10 THEN 'Notable Drop'
        ELSE 'Normal'
    END AS change_flag
FROM pivoted;
GO

-- ── View 4: Coaching institute performance (Page 4) ───────────
CREATE OR ALTER VIEW vw_coaching_performance AS
WITH perf AS (
    SELECT
        ci.coaching_id,
        ci.institute_name,
        ci.city,
        s.state_name,
        ci.known_for,
        e.exam_year,
        COUNT(c.candidate_id)                                         AS total_enrolled,
        COUNT(CASE WHEN fr.all_india_rank <= 1000 THEN 1 END)         AS top_1000_count,
        COUNT(CASE WHEN fr.total_score    >= 600  THEN 1 END)         AS above_600_count,
        ROUND(AVG(fr.total_score), 2)                                 AS avg_score,
        MAX(fr.total_score)                                            AS highest_score
    FROM dim_coaching ci
    JOIN dim_state s     ON ci.state_id             = s.state_id
    JOIN dim_candidate c ON c.coaching_institute_id = ci.coaching_id
    JOIN fact_results fr ON fr.candidate_id         = c.candidate_id
    JOIN dim_exam e      ON fr.exam_id              = e.exam_id
    WHERE e.exam_name = 'NEET-UG'
    GROUP BY ci.coaching_id, ci.institute_name, ci.city,
             s.state_name, ci.known_for, e.exam_year
    HAVING COUNT(c.candidate_id) >= 10
),
nat AS (
    SELECT
        e.exam_year,
        CAST(COUNT(CASE WHEN fr.all_india_rank <= 1000 THEN 1 END) AS FLOAT)
        / NULLIF(COUNT(*), 0) AS nat_top1000_rate
    FROM fact_results fr
    JOIN dim_exam e ON fr.exam_id = e.exam_id
    WHERE e.exam_name = 'NEET-UG'
    GROUP BY e.exam_year
)
SELECT
    p.*,
    ROUND(100.0 * p.top_1000_count / NULLIF(p.total_enrolled, 0), 2)  AS top1000_pct,
    ROUND(n.nat_top1000_rate * 100, 4)                                  AS national_top1000_pct,
    ROUND(
        (100.0 * p.top_1000_count / NULLIF(p.total_enrolled, 0))
        / NULLIF(n.nat_top1000_rate * 100, 0), 1
    )                                                                    AS rate_multiplier,
    CASE
        WHEN (100.0 * p.top_1000_count / NULLIF(p.total_enrolled,0))
             / NULLIF(n.nat_top1000_rate * 100, 0) > 5 THEN 'Suspicious'
        WHEN (100.0 * p.top_1000_count / NULLIF(p.total_enrolled,0))
             / NULLIF(n.nat_top1000_rate * 100, 0) > 2 THEN 'Elevated'
        ELSE 'Normal'
    END AS performance_flag
FROM perf p
JOIN nat n ON p.exam_year = n.exam_year;
GO

-- ── View 5: Complaint funnel by exam (Page 5) ────────────────
CREATE OR ALTER VIEW vw_complaint_funnel AS
SELECT
    e.exam_name,
    e.exam_year,
    e.conducting_body,
    COUNT(fc.complaint_id)                                                         AS total_complaints,
    SUM(CASE WHEN fc.status IN ('Under Investigation','FIR Filed','Arrested')
             THEN 1 ELSE 0 END)                                                    AS investigated,
    SUM(CASE WHEN fc.status IN ('FIR Filed','Arrested')
             THEN 1 ELSE 0 END)                                                    AS fir_filed,
    SUM(CASE WHEN fc.status = 'Arrested'
             THEN 1 ELSE 0 END)                                                    AS led_to_arrest,
    SUM(fc.arrested_count)                                                          AS persons_arrested,
    COUNT(DISTINCT fc.center_id)                                                    AS centers_implicated,
    ROUND(100.0 * SUM(CASE WHEN fc.status IN ('Under Investigation','FIR Filed','Arrested')
             THEN 1 ELSE 0 END) / NULLIF(COUNT(fc.complaint_id),0), 1)            AS investigation_rate,
    ROUND(100.0 * SUM(CASE WHEN fc.status IN ('FIR Filed','Arrested')
             THEN 1 ELSE 0 END) / NULLIF(COUNT(fc.complaint_id),0), 1)            AS fir_rate,
    ROUND(100.0 * SUM(CASE WHEN fc.status = 'Arrested'
             THEN 1 ELSE 0 END) / NULLIF(COUNT(fc.complaint_id),0), 1)            AS arrest_rate
FROM fact_complaints fc
JOIN dim_exam e ON fc.exam_id = e.exam_id
GROUP BY e.exam_name, e.exam_year, e.conducting_body;
GO

-- ── View 6: Complaint detail with center + state (Page 5 table)
CREATE OR ALTER VIEW vw_complaint_detail AS
SELECT
    fc.complaint_id,
    e.exam_name,
    e.exam_year,
    ec.center_name,
    ec.city           AS center_city,
    s.state_name,
    fc.complaint_date,
    fc.complaint_type,
    fc.complaint_source,
    fc.status,
    fc.fir_number,
    fc.fir_date,
    fc.arrested_count,
    DATEDIFF(DAY, fc.complaint_date, ISNULL(fc.fir_date, fc.complaint_date)) AS days_to_fir
FROM fact_complaints fc
JOIN dim_exam e                  ON fc.exam_id   = e.exam_id
LEFT JOIN dim_exam_center ec     ON fc.center_id = ec.center_id
LEFT JOIN dim_state s            ON ec.state_id  = s.state_id;
GO

-- ── Verify all 6 views exist ─────────────────────────────────
SELECT
    name         AS view_name,
    create_date,
    modify_date
FROM sys.views
WHERE name LIKE 'vw_%'
ORDER BY name;
GO


============================================================
--  ADMIN - @arunofficial25
============================================================

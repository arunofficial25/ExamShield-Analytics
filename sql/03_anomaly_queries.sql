-- ============================================================
--  EXAMSHIELD ANALYTICS — Step 4: Run Anomaly Queries
--  Database : ExamShieldDB
--  Run each query block separately in SSMS (Alt + X)
--  Our data IDs: NEET-UG 2026 exam_id = 2
--                 Leaked center IDs     = 63, 64, 65
--                 Suspicious coaching   = 14, 15
-- ============================================================
USE ExamShieldDB;
GO

-- ============================================================
-- QUERY 1: Center-wise Z-score anomaly detection
-- Expected: Centers 63, 64, 65 appear with z_score > 3
--           risk_level = 'HIGH RISK'
-- ============================================================

WITH nat_stats AS (
    SELECT
        AVG(total_score)    AS nat_avg,
        STDEV(total_score)  AS nat_std
    FROM fact_results fr
    JOIN dim_exam e ON fr.exam_id = e.exam_id
    WHERE e.exam_name = 'NEET-UG' AND e.exam_year = 2026
),
center_stats AS (
    SELECT
        ec.center_id,
        ec.center_name,
        ec.city,
        s.state_name,
        COUNT(fr.candidate_id)       AS total_candidates,
        AVG(fr.total_score)          AS center_avg,
        STDEV(fr.total_score)        AS center_std,
        SUM(fr.grace_marks_awarded)  AS total_grace_marks
    FROM fact_results fr
    JOIN dim_exam_center ec ON fr.center_id = ec.center_id
    JOIN dim_state s        ON ec.state_id  = s.state_id
    JOIN dim_exam e         ON fr.exam_id   = e.exam_id
    WHERE e.exam_name = 'NEET-UG' AND e.exam_year = 2026
    GROUP BY ec.center_id, ec.center_name, ec.city, s.state_name
)
SELECT
    cs.center_id,
    cs.center_name,
    cs.city,
    cs.state_name,
    cs.total_candidates,
    ROUND(cs.center_avg, 2)                                                    AS center_avg,
    ROUND(ns.nat_avg, 2)                                                       AS national_avg,
    ROUND(cs.center_avg - ns.nat_avg, 2)                                       AS score_gap,
    ROUND((cs.center_avg - ns.nat_avg) / NULLIF(ns.nat_std, 0), 2)            AS z_score,
    cs.total_grace_marks,
    CASE
        WHEN (cs.center_avg - ns.nat_avg) / NULLIF(ns.nat_std,0) > 2 THEN 'HIGH RISK'
        WHEN (cs.center_avg - ns.nat_avg) / NULLIF(ns.nat_std,0) > 1 THEN 'MEDIUM RISK'
        ELSE 'NORMAL'
    END AS risk_level
FROM center_stats cs
CROSS JOIN nat_stats ns
WHERE (cs.center_avg - ns.nat_avg) / NULLIF(ns.nat_std, 0) > 1
ORDER BY z_score DESC;

-- ============================================================
-- QUERY 2: Grace marks fraud detection
-- Expected: Centers 63–65 show grace_pct ~38–41%
--           National avg grace_pct is ~4%
-- ============================================================

WITH grace_by_center AS (
    SELECT
        fr.center_id,
        ec.center_name,
        s.state_name,
        COUNT(fr.candidate_id)                                           AS total_students,
        SUM(CASE WHEN fr.grace_marks_awarded > 0 THEN 1 ELSE 0 END)    AS students_with_grace,
        AVG(CAST(fr.grace_marks_awarded AS FLOAT))                      AS avg_grace,
        MAX(fr.grace_marks_awarded)                                      AS max_grace
    FROM fact_results fr
    JOIN dim_exam_center ec ON fr.center_id = ec.center_id
    JOIN dim_state s        ON ec.state_id  = s.state_id
    JOIN dim_exam e         ON fr.exam_id   = e.exam_id
    WHERE e.exam_name = 'NEET-UG' AND e.exam_year = 2026
    GROUP BY fr.center_id, ec.center_name, s.state_name
),
nat_grace AS (
    SELECT AVG(CAST(grace_marks_awarded AS FLOAT)) AS nat_avg_grace
    FROM fact_results fr
    JOIN dim_exam e ON fr.exam_id = e.exam_id
    WHERE e.exam_name = 'NEET-UG' AND e.exam_year = 2026
)
SELECT
    gc.center_id,
    gc.center_name,
    gc.state_name,
    gc.total_students,
    gc.students_with_grace,
    ROUND(100.0 * gc.students_with_grace / gc.total_students, 2) AS grace_pct,
    ROUND(gc.avg_grace, 2)                                        AS avg_grace_marks,
    gc.max_grace,
    ROUND(ng.nat_avg_grace, 4)                                    AS national_avg_grace,
    ROUND(gc.avg_grace - ng.nat_avg_grace, 2)                    AS deviation_from_national
FROM grace_by_center gc
CROSS JOIN nat_grace ng
WHERE gc.students_with_grace > 0
ORDER BY grace_pct DESC;

-- ============================================================
-- QUERY 3: Suspicious early submission (prior knowledge indicator)
-- Expected: Candidates from centers 63–65 appear with
--           early_z_score > 2 AND total_score > 650
-- ============================================================

WITH session_stats AS (
    SELECT
        fr.session_id,
        AVG(fr.time_taken_minutes)   AS avg_time,
        STDEV(fr.time_taken_minutes) AS std_time
    FROM fact_results fr
    JOIN dim_session ds ON fr.session_id = ds.session_id
    JOIN dim_exam e     ON ds.exam_id   = e.exam_id
    WHERE e.exam_name = 'NEET-UG' AND e.exam_year = 2026
    GROUP BY fr.session_id
),
flagged AS (
    SELECT
        c.candidate_id,
        c.full_name,
        c.home_city,
        st.state_name,
        ec.center_id,
        ec.center_name,
        fr.total_score,
        fr.time_taken_minutes,
        ROUND(ss.avg_time, 1)                                               AS session_avg_time,
        ROUND((ss.avg_time - fr.time_taken_minutes) / ss.std_time, 2)      AS early_z_score,
        fr.grace_marks_awarded,
        ci.institute_name                                                    AS coaching_institute
    FROM fact_results fr
    JOIN dim_candidate   c   ON fr.candidate_id        = c.candidate_id
    JOIN dim_state       st  ON c.home_state_id        = st.state_id
    JOIN dim_exam_center ec  ON fr.center_id           = ec.center_id
    JOIN session_stats   ss  ON fr.session_id          = ss.session_id
    LEFT JOIN dim_coaching ci ON c.coaching_institute_id = ci.coaching_id
    JOIN dim_exam        e   ON fr.exam_id             = e.exam_id
    WHERE e.exam_name = 'NEET-UG' AND e.exam_year = 2026
)
SELECT TOP 50
    candidate_id,
    full_name,
    home_city,
    state_name,
    center_id,
    center_name,
    total_score,
    time_taken_minutes,
    session_avg_time,
    early_z_score,
    grace_marks_awarded,
    coaching_institute
FROM flagged
WHERE early_z_score > 2
  AND total_score   > 650
ORDER BY early_z_score DESC, total_score DESC;

-- ============================================================
-- QUERY 4: Coaching institute top-rank rate multiplier
-- Expected: Pinnacle Medical Academy and TopMed Institute
--           show rate_multiplier >> 10x national rate
-- ============================================================

WITH institute_perf AS (
    SELECT
        ci.coaching_id,
        ci.institute_name,
        ci.city,
        st.state_name,
        COUNT(c.candidate_id)                                           AS total_enrolled,
        COUNT(CASE WHEN fr.all_india_rank <= 1000 THEN 1 END)          AS top_1000_count,
        COUNT(CASE WHEN fr.total_score    >= 600  THEN 1 END)          AS above_600_count,
        ROUND(AVG(fr.total_score), 2)                                   AS avg_score
    FROM dim_coaching ci
    JOIN dim_state st    ON ci.state_id             = st.state_id
    JOIN dim_candidate c ON c.coaching_institute_id = ci.coaching_id
    JOIN fact_results fr ON fr.candidate_id         = c.candidate_id
    JOIN dim_exam e      ON fr.exam_id              = e.exam_id
    WHERE e.exam_name = 'NEET-UG' AND e.exam_year = 2026
      AND ci.known_for = 'NEET'
    GROUP BY ci.coaching_id, ci.institute_name, ci.city, st.state_name
    HAVING COUNT(c.candidate_id) >= 10
),
nat_rate AS (
    SELECT
        CAST(COUNT(CASE WHEN fr.all_india_rank <= 1000 THEN 1 END) AS FLOAT)
        / NULLIF(COUNT(*), 0) AS nat_top1000_rate
    FROM fact_results fr
    JOIN dim_exam e ON fr.exam_id = e.exam_id
    WHERE e.exam_name = 'NEET-UG' AND e.exam_year = 2026
)
SELECT
    ip.coaching_id,
    ip.institute_name,
    ip.city,
    ip.state_name,
    ip.total_enrolled,
    ip.top_1000_count,
    ip.above_600_count,
    ip.avg_score,
    ROUND(100.0 * ip.top_1000_count / ip.total_enrolled, 2)        AS institute_top1000_pct,
    ROUND(nr.nat_top1000_rate * 100, 4)                             AS national_top1000_pct,
    ROUND(
        (100.0 * ip.top_1000_count / NULLIF(ip.total_enrolled, 0))
        / NULLIF(nr.nat_top1000_rate * 100, 0), 1
    )                                                               AS rate_multiplier
FROM institute_perf ip
CROSS JOIN nat_rate nr
ORDER BY rate_multiplier DESC;

-- ============================================================
-- QUERY 5: State-level score spike — 2025 vs 2026
-- Expected: Bihar and Jharkhand show SUSPICIOUS SPIKE
--           because leaked centers are in those states
-- ============================================================

WITH yearly_state AS (
    SELECT
        s.state_name,
        s.region,
        e.exam_year,
        COUNT(fr.candidate_id)                                    AS total_candidates,
        AVG(fr.total_score)                                        AS avg_score,
        COUNT(CASE WHEN fr.all_india_rank <= 100 THEN 1 END)      AS top_100_count
    FROM fact_results fr
    JOIN dim_candidate c ON fr.candidate_id = c.candidate_id
    JOIN dim_state s     ON c.home_state_id  = s.state_id
    JOIN dim_exam e      ON fr.exam_id       = e.exam_id
    WHERE e.exam_name = 'NEET-UG' AND e.exam_year IN (2025, 2026)
    GROUP BY s.state_name, s.region, e.exam_year
),
pivoted AS (
    SELECT
        state_name,
        region,
        MAX(CASE WHEN exam_year = 2025 THEN avg_score     END) AS avg_2025,
        MAX(CASE WHEN exam_year = 2026 THEN avg_score     END) AS avg_2026,
        MAX(CASE WHEN exam_year = 2025 THEN top_100_count END) AS top100_2025,
        MAX(CASE WHEN exam_year = 2026 THEN top_100_count END) AS top100_2026,
        MAX(CASE WHEN exam_year = 2025 THEN total_candidates END) AS n_2025,
        MAX(CASE WHEN exam_year = 2026 THEN total_candidates END) AS n_2026
    FROM yearly_state
    GROUP BY state_name, region
)
SELECT
    state_name,
    region,
    ROUND(avg_2025, 2)                                                     AS avg_2025,
    ROUND(avg_2026, 2)                                                     AS avg_2026,
    ROUND(avg_2026 - avg_2025, 2)                                          AS score_delta,
    ROUND(100.0 * (avg_2026 - avg_2025) / NULLIF(avg_2025, 0), 2)         AS pct_change,
    top100_2025,
    top100_2026,
    n_2025,
    n_2026,
    CASE
        WHEN (avg_2026 - avg_2025) > 20  THEN '🚨 SUSPICIOUS SPIKE'
        WHEN (avg_2026 - avg_2025) > 10  THEN '⚠ NOTABLE RISE'
        WHEN (avg_2026 - avg_2025) < -10 THEN '↓ NOTABLE DROP'
        ELSE 'NORMAL VARIATION'
    END AS change_flag
FROM pivoted
ORDER BY score_delta DESC;

-- ============================================================
-- QUERY 6: Complaint-to-arrest funnel + RANK() window function
-- Expected: NEET-UG 2026 has most complaints, highest arrest rate
--           RANK() = 1 for 2026
-- ============================================================

WITH complaint_agg AS (
    SELECT
        e.exam_name,
        e.exam_year,
        COUNT(*)                                                                    AS total_complaints,
        SUM(CASE WHEN fc.status IN ('Under Investigation','FIR Filed','Arrested')
                 THEN 1 ELSE 0 END)                                                AS investigated,
        SUM(CASE WHEN fc.status IN ('FIR Filed','Arrested')
                 THEN 1 ELSE 0 END)                                                AS fir_filed,
        SUM(CASE WHEN fc.status = 'Arrested'
                 THEN 1 ELSE 0 END)                                                AS led_to_arrest,
        SUM(fc.arrested_count)                                                      AS persons_arrested,
        COUNT(DISTINCT fc.center_id)                                                AS centers_implicated
    FROM fact_complaints fc
    JOIN dim_exam e ON fc.exam_id = e.exam_id
    GROUP BY e.exam_name, e.exam_year
)
SELECT
    exam_name,
    exam_year,
    total_complaints,
    investigated,
    fir_filed,
    led_to_arrest,
    persons_arrested,
    centers_implicated,
    ROUND(100.0 * investigated   / NULLIF(total_complaints, 0), 1)   AS investigation_rate_pct,
    ROUND(100.0 * fir_filed      / NULLIF(total_complaints, 0), 1)   AS fir_rate_pct,
    ROUND(100.0 * led_to_arrest  / NULLIF(total_complaints, 0), 1)   AS arrest_rate_pct,
    RANK() OVER (ORDER BY total_complaints DESC)                       AS complaint_volume_rank
FROM complaint_agg
ORDER BY exam_year DESC, total_complaints DESC;

-- ============================================================
-- BONUS: Quick sanity check — view vw_center_risk_summary
--        (this is what Power BI Page 2 will connect to)
-- ============================================================

SELECT TOP 10 *
FROM vw_center_risk_summary
WHERE exam_year = 2026
ORDER BY z_score DESC;


============================================================
--  OWNER — @arunofficial25
============================================================

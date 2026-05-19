-- ============================================================
--  EXAMSHIELD ANALYTICS — Step 1: Schema (safe run)
--  Run this whenever you need a clean slate.
--  ============================================================

USE master;
GO

-- Drop the database completely and start fresh
IF DB_ID('ExamShieldDB') IS NOT NULL
BEGIN
    ALTER DATABASE ExamShieldDB SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE ExamShieldDB;
    PRINT 'Existing ExamShieldDB dropped.';
END
GO

CREATE DATABASE ExamShieldDB;
GO
USE ExamShieldDB;
GO
PRINT 'ExamShieldDB created.';
GO

-- ============================================================
--  DIMENSION TABLES
-- ============================================================

CREATE TABLE dim_state (
    state_id    INT           PRIMARY KEY IDENTITY(1,1),
    state_name  VARCHAR(100)  NOT NULL,
    region      VARCHAR(50)   NOT NULL
);
GO

CREATE TABLE dim_exam_center (
    center_id         INT           PRIMARY KEY IDENTITY(1,1),
    center_name       VARCHAR(200)  NOT NULL,
    city              VARCHAR(100)  NOT NULL,
    state_id          INT           NOT NULL REFERENCES dim_state(state_id),
    center_type       VARCHAR(50)   NOT NULL DEFAULT 'Govt',
    capacity          INT           NOT NULL,
    invigilator_count INT           NOT NULL DEFAULT 0,
    CCTV_installed    BIT           NOT NULL DEFAULT 1,
    lat               DECIMAL(9,6)  NULL,
    lng               DECIMAL(9,6)  NULL
);
GO

CREATE TABLE dim_exam (
    exam_id         INT           PRIMARY KEY IDENTITY(1,1),
    exam_name       VARCHAR(100)  NOT NULL,
    exam_year       INT           NOT NULL,
    conducting_body VARCHAR(100)  NOT NULL,
    total_marks     INT           NOT NULL,
    passing_marks   INT           NULL,
    total_seats     INT           NULL,
    CONSTRAINT uq_exam UNIQUE (exam_name, exam_year)
);
GO

CREATE TABLE dim_session (
    session_id                   INT          PRIMARY KEY IDENTITY(1,1),
    exam_id                      INT          NOT NULL REFERENCES dim_exam(exam_id),
    session_date                 DATE         NOT NULL,
    shift                        VARCHAR(20)  NOT NULL DEFAULT 'Morning',
    paper_set_code               VARCHAR(10)  NOT NULL DEFAULT 'A',
    question_paper_dispatched_at DATETIME     NULL,
    exam_start_time              TIME         NOT NULL,
    exam_end_time                TIME         NOT NULL
);
GO

CREATE TABLE dim_coaching (
    coaching_id    INT           PRIMARY KEY IDENTITY(1,1),
    institute_name VARCHAR(200)  NOT NULL,
    city           VARCHAR(100)  NOT NULL,
    state_id       INT           NOT NULL REFERENCES dim_state(state_id),
    known_for      VARCHAR(100)  NOT NULL DEFAULT 'NEET'
);
GO

CREATE TABLE dim_candidate (
    candidate_id          INT           PRIMARY KEY IDENTITY(1,1),
    full_name             VARCHAR(200)  NOT NULL,
    dob                   DATE          NOT NULL,
    gender                VARCHAR(10)   NOT NULL,
    category              VARCHAR(20)   NOT NULL DEFAULT 'GEN',
    home_state_id         INT           NOT NULL REFERENCES dim_state(state_id),
    home_city             VARCHAR(100)  NOT NULL,
    coaching_institute_id INT           NULL     REFERENCES dim_coaching(coaching_id),
    assigned_center_id    INT           NOT NULL REFERENCES dim_exam_center(center_id),
    assigned_session_id   INT           NOT NULL REFERENCES dim_session(session_id),
    registration_date     DATE          NOT NULL
);
GO

-- ============================================================
--  FACT TABLES
-- ============================================================

CREATE TABLE fact_results (
    result_id           INT            PRIMARY KEY IDENTITY(1,1),
    candidate_id        INT            NOT NULL REFERENCES dim_candidate(candidate_id),
    exam_id             INT            NOT NULL REFERENCES dim_exam(exam_id),
    center_id           INT            NOT NULL REFERENCES dim_exam_center(center_id),
    session_id          INT            NOT NULL REFERENCES dim_session(session_id),
    total_score         DECIMAL(6,2)   NOT NULL DEFAULT 0,
    physics_score       DECIMAL(5,2)   NOT NULL DEFAULT 0,
    chemistry_score     DECIMAL(5,2)   NOT NULL DEFAULT 0,
    biology_score       DECIMAL(5,2)   NOT NULL DEFAULT 0,
    percentile          DECIMAL(8,5)   NULL,
    all_india_rank      INT            NULL,
    time_taken_minutes  INT            NULL,
    submission_time     TIME           NULL,
    grace_marks_awarded INT            NOT NULL DEFAULT 0,
    is_cancelled        BIT            NOT NULL DEFAULT 0,
    cancellation_reason VARCHAR(300)   NULL,
    CONSTRAINT uq_result UNIQUE (candidate_id, exam_id)
);
GO

CREATE TABLE fact_complaints (
    complaint_id     INT           PRIMARY KEY IDENTITY(1,1),
    exam_id          INT           NOT NULL REFERENCES dim_exam(exam_id),
    session_id       INT           NULL     REFERENCES dim_session(session_id),
    center_id        INT           NULL     REFERENCES dim_exam_center(center_id),
    complaint_date   DATE          NOT NULL,
    complaint_type   VARCHAR(100)  NOT NULL,
    complaint_source VARCHAR(100)  NOT NULL,
    status           VARCHAR(50)   NOT NULL DEFAULT 'Pending',
    fir_number       VARCHAR(50)   NULL,
    fir_date         DATE          NULL,
    arrested_count   INT           NOT NULL DEFAULT 0,
    notes            VARCHAR(500)  NULL
);
GO

-- ============================================================
--  REFERENCE TABLE
-- ============================================================

CREATE TABLE ref_score_baseline (
    baseline_id         INT           PRIMARY KEY IDENTITY(1,1),
    exam_id             INT           NOT NULL REFERENCES dim_exam(exam_id),
    score_range_from    INT           NOT NULL,
    score_range_to      INT           NOT NULL,
    expected_percentage DECIMAL(6,3)  NOT NULL,
    reference_year      INT           NOT NULL,
    CONSTRAINT uq_baseline UNIQUE (exam_id, score_range_from, score_range_to, reference_year)
);
GO

-- ============================================================
--  INDEXES
-- ============================================================

CREATE INDEX ix_results_exam     ON fact_results (exam_id);
CREATE INDEX ix_results_center   ON fact_results (center_id);
CREATE INDEX ix_results_session  ON fact_results (session_id);
CREATE INDEX ix_results_score    ON fact_results (total_score DESC);
CREATE INDEX ix_results_rank     ON fact_results (all_india_rank ASC);
CREATE INDEX ix_results_grace    ON fact_results (grace_marks_awarded DESC);
CREATE INDEX ix_results_time     ON fact_results (time_taken_minutes ASC);

CREATE INDEX ix_complaints_exam    ON fact_complaints (exam_id);
CREATE INDEX ix_complaints_center  ON fact_complaints (center_id);
CREATE INDEX ix_complaints_status  ON fact_complaints (status);
CREATE INDEX ix_complaints_date    ON fact_complaints (complaint_date DESC);

CREATE INDEX ix_cand_center    ON dim_candidate (assigned_center_id);
CREATE INDEX ix_cand_coaching  ON dim_candidate (coaching_institute_id);
CREATE INDEX ix_cand_state     ON dim_candidate (home_state_id);
GO

-- ============================================================
--  VIEWS (for Power BI direct connection)
-- ============================================================

-- View 1: Full flat result row — one row per candidate
CREATE VIEW vw_results_flat AS
SELECT
    fr.result_id,
    c.full_name,
    c.gender,
    c.category,
    st.state_name        AS home_state,
    st.region,
    ec.center_name,
    ec.city              AS center_city,
    cs.state_name        AS center_state,
    ds.session_date,
    ds.shift,
    ds.paper_set_code,
    e.exam_name,
    e.exam_year,
    e.conducting_body,
    fr.total_score,
    fr.physics_score,
    fr.chemistry_score,
    fr.biology_score,
    fr.percentile,
    fr.all_india_rank,
    fr.time_taken_minutes,
    fr.grace_marks_awarded,
    fr.is_cancelled,
    ci.institute_name    AS coaching_institute,
    ci.city              AS coaching_city
FROM fact_results fr
JOIN dim_candidate   c   ON fr.candidate_id          = c.candidate_id
JOIN dim_state       st  ON c.home_state_id           = st.state_id
JOIN dim_exam_center ec  ON fr.center_id              = ec.center_id
JOIN dim_state       cs  ON ec.state_id               = cs.state_id
JOIN dim_session     ds  ON fr.session_id             = ds.session_id
JOIN dim_exam        e   ON fr.exam_id                = e.exam_id
LEFT JOIN dim_coaching ci ON c.coaching_institute_id  = ci.coaching_id;
GO

-- View 2: Center-level risk summary
-- FIX: renamed CTE from 'national' to 'nat_stats'
--      ('national' is a reserved keyword in SQL Server)
CREATE VIEW vw_center_risk_summary AS
WITH nat_stats AS (
    SELECT
        fr.exam_id,
        AVG(fr.total_score)    AS nat_avg,
        STDEV(fr.total_score)  AS nat_std
    FROM fact_results fr
    GROUP BY fr.exam_id
)
SELECT
    ec.center_id,
    ec.center_name,
    ec.city,
    s.state_name,
    e.exam_name,
    e.exam_year,
    COUNT(fr.candidate_id)                                           AS total_candidates,
    AVG(fr.total_score)                                              AS center_avg,
    STDEV(fr.total_score)                                            AS center_std,
    SUM(fr.grace_marks_awarded)                                      AS total_grace_marks,
    SUM(CASE WHEN fr.grace_marks_awarded > 0 THEN 1 ELSE 0 END)     AS students_with_grace,
    ROUND((AVG(fr.total_score) - n.nat_avg) / NULLIF(n.nat_std,0), 3) AS z_score,
    CASE
        WHEN (AVG(fr.total_score) - n.nat_avg) / NULLIF(n.nat_std,0) >  2 THEN 'HIGH RISK'
        WHEN (AVG(fr.total_score) - n.nat_avg) / NULLIF(n.nat_std,0) >  1 THEN 'MEDIUM RISK'
        WHEN (AVG(fr.total_score) - n.nat_avg) / NULLIF(n.nat_std,0) < -1 THEN 'BELOW AVERAGE'
        ELSE 'NORMAL'
    END AS risk_level
FROM fact_results fr
JOIN dim_exam_center ec ON fr.center_id = ec.center_id
JOIN dim_state       s  ON ec.state_id  = s.state_id
JOIN dim_exam        e  ON fr.exam_id   = e.exam_id
JOIN nat_stats       n  ON fr.exam_id   = n.exam_id
GROUP BY
    ec.center_id, ec.center_name, ec.city, s.state_name,
    e.exam_name, e.exam_year, n.nat_avg, n.nat_std;
GO

-- ============================================================
--  VERIFY — uncomment and run after loading data
-- ============================================================
/*
SELECT 'dim_state'          AS tbl, COUNT(*) AS rows FROM dim_state          UNION ALL
SELECT 'dim_exam_center'    AS tbl, COUNT(*) AS rows FROM dim_exam_center    UNION ALL
SELECT 'dim_exam'           AS tbl, COUNT(*) AS rows FROM dim_exam           UNION ALL
SELECT 'dim_session'        AS tbl, COUNT(*) AS rows FROM dim_session        UNION ALL
SELECT 'dim_coaching'       AS tbl, COUNT(*) AS rows FROM dim_coaching       UNION ALL
SELECT 'dim_candidate'      AS tbl, COUNT(*) AS rows FROM dim_candidate      UNION ALL
SELECT 'fact_results'       AS tbl, COUNT(*) AS rows FROM fact_results       UNION ALL
SELECT 'fact_complaints'    AS tbl, COUNT(*) AS rows FROM fact_complaints    UNION ALL
SELECT 'ref_score_baseline' AS tbl, COUNT(*) AS rows FROM ref_score_baseline;
*/


============================================================
--  USER — @arunofficial25
============================================================

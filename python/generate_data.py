"""
ExamShield Analytics — Step 2: Sample Data Generator
=====================================================
Generates ~38,000 NEET-UG 2025 & 2026 candidate records.
Three "leaked" exam centers are intentionally biased so every
anomaly query fires clearly when you run them in Step 4.

Leaked center signatures planted in the data:
  ✦ Avg score ~620 vs national avg ~270
  ✦ 30% of students submit in under 95 minutes (3-hr exam)
  ✦ 38% of students receive grace marks (national avg ~4%)
  ✦ Candidates cluster from 2 suspicious coaching institutes

Requirements:
    pip install pyodbc faker

Run:
    python examshield_step2_generate_data.py
"""

import pyodbc
import random
import bisect
import datetime
from faker import Faker

fake = Faker('en_IN')
random.seed(42)

# ── CONFIG ─────────────────────────────────────────────────────
# Change SERVER to your SQL Server instance name if needed.
# If you use SQL Auth instead of Windows Auth, replace
# Trusted_Connection=yes with UID=youruser;PWD=yourpass
SERVER   = 'localhost'
DATABASE = 'ExamShieldDB'
CONN_STR = (
    f"DRIVER={{ODBC Driver 17 for SQL Server}};"
    f"SERVER={SERVER};DATABASE={DATABASE};Trusted_Connection=yes;"
)
# If the above driver fails, try: DRIVER={{SQL Server}}

# ── REFERENCE DATA ─────────────────────────────────────────────

STATES = [
    ('Uttar Pradesh',    'North'),   ('Bihar',            'East'),
    ('Rajasthan',        'North'),   ('Maharashtra',      'West'),
    ('Karnataka',        'South'),   ('Tamil Nadu',       'South'),
    ('Delhi',            'North'),   ('Haryana',          'North'),
    ('Madhya Pradesh',   'Central'), ('Gujarat',          'West'),
    ('West Bengal',      'East'),    ('Telangana',        'South'),
    ('Andhra Pradesh',   'South'),   ('Punjab',           'North'),
    ('Kerala',           'South'),   ('Odisha',           'East'),
    ('Jharkhand',        'East'),    ('Assam',            'NE'),
    ('Uttarakhand',      'North'),   ('Himachal Pradesh', 'North'),
]

CITIES = {
    'Uttar Pradesh':    ['Lucknow','Kanpur','Agra','Varanasi','Allahabad','Meerut'],
    'Bihar':            ['Patna','Gaya','Bhagalpur','Muzaffarpur','Nalanda'],
    'Rajasthan':        ['Jaipur','Jodhpur','Kota','Udaipur','Ajmer'],
    'Maharashtra':      ['Mumbai','Pune','Nagpur','Nashik','Aurangabad'],
    'Karnataka':        ['Bengaluru','Mysuru','Hubli','Mangaluru','Belagavi'],
    'Tamil Nadu':       ['Chennai','Coimbatore','Madurai','Salem','Tiruchirappalli'],
    'Delhi':            ['New Delhi','Dwarka','Rohini','Lajpat Nagar'],
    'Haryana':          ['Gurugram','Faridabad','Hisar','Rohtak','Panipat'],
    'Madhya Pradesh':   ['Bhopal','Indore','Jabalpur','Gwalior','Ujjain'],
    'Gujarat':          ['Ahmedabad','Surat','Vadodara','Rajkot','Gandhinagar'],
    'West Bengal':      ['Kolkata','Howrah','Durgapur','Asansol','Siliguri'],
    'Telangana':        ['Hyderabad','Warangal','Nizamabad','Karimnagar'],
    'Andhra Pradesh':   ['Visakhapatnam','Vijayawada','Guntur','Tirupati'],
    'Punjab':           ['Amritsar','Ludhiana','Jalandhar','Patiala','Mohali'],
    'Kerala':           ['Thiruvananthapuram','Kochi','Kozhikode','Thrissur'],
    'Odisha':           ['Bhubaneswar','Cuttack','Rourkela','Berhampur'],
    'Jharkhand':        ['Ranchi','Jamshedpur','Dhanbad','Bokaro','Hazaribagh'],
    'Assam':            ['Guwahati','Silchar','Dibrugarh','Jorhat'],
    'Uttarakhand':      ['Dehradun','Haridwar','Rishikesh','Nainital'],
    'Himachal Pradesh': ['Shimla','Dharamshala','Mandi','Solan'],
}

# Last 2 institutes are the suspicious ones (linked to leaked centers)
COACHING = [
    ('Allen Career Institute',  'Kota',       'Rajasthan',  'NEET'),
    ('Aakash Institute',        'New Delhi',   'Delhi',      'NEET'),
    ('FIITJEE',                 'New Delhi',   'Delhi',      'IIT-JEE'),
    ('Narayana Group',          'Hyderabad',  'Telangana',  'NEET'),
    ('Sri Chaitanya',           'Hyderabad',  'Telangana',  'NEET'),
    ('Resonance',               'Kota',       'Rajasthan',  'NEET'),
    ('Brilliant Study Centre',  'Kochi',      'Kerala',     'NEET'),
    ('Career Point',            'Kota',       'Rajasthan',  'NEET'),
    ('T.I.M.E.',                'Hyderabad',  'Telangana',  'UPSC'),
    ('Vajiram & Ravi',          'New Delhi',   'Delhi',      'UPSC'),
    ('Vision IAS',              'New Delhi',   'Delhi',      'UPSC'),
    ('Byjus NEET Prep',         'Bengaluru',  'Karnataka',  'NEET'),
    ('Unacademy NEET',          'Bengaluru',  'Karnataka',  'NEET'),
    # ↓ Suspicious — connected to leaked centers (Bihar/Jharkhand leak pattern)
    ('Pinnacle Medical Academy','Patna',       'Bihar',      'NEET'),
    ('TopMed Institute',        'Hazaribagh', 'Jharkhand',  'NEET'),
]

# Weighted category list matching real NEET applicant distribution
CATEGORIES = ['GEN']*50 + ['OBC']*27 + ['SC']*15 + ['ST']*5 + ['EWS']*3

# Expected score bands from historical NEET data (for ref_score_baseline)
SCORE_BASELINE = [
    (0,   100,  5.2),
    (101, 200, 12.8),
    (201, 300, 22.5),
    (301, 400, 28.0),
    (401, 500, 18.3),
    (501, 600,  9.5),
    (601, 720,  3.7),
]

# ── HELPERS ────────────────────────────────────────────────────

def clamp(val, lo, hi):
    return max(lo, min(hi, val))

def gi(mu, sigma, lo, hi):
    """Gaussian integer, clamped."""
    return clamp(round(random.gauss(mu, sigma)), lo, hi)

def gf(mu, sigma, lo, hi):
    """Gaussian float, clamped to 2 decimals."""
    return round(clamp(random.gauss(mu, sigma), lo, hi), 2)

def bulk(cur, sql, rows, batch=500, label=''):
    for i in range(0, len(rows), batch):
        cur.executemany(sql, rows[i:i+batch])
    print(f"  ✓ {label or 'rows'}: {len(rows):,} inserted")

# ── MAIN ───────────────────────────────────────────────────────

def main():
    print("=" * 55)
    print("  ExamShield — Step 2: Data Generation")
    print("=" * 55)

    conn = pyodbc.connect(CONN_STR)
    conn.autocommit = False
    cur = conn.cursor()
    print("Connected ✓\n")

    # ── 1. dim_state ──────────────────────────────────────────
    print("[1/9] dim_state")
    cur.executemany("INSERT INTO dim_state(state_name,region) VALUES(?,?)", STATES)
    conn.commit()
    cur.execute("SELECT state_id, state_name FROM dim_state")
    state_map = {r.state_name: r.state_id for r in cur.fetchall()}
    print(f"  ✓ {len(state_map)} states")

    # ── 2. dim_exam ───────────────────────────────────────────
    print("[2/9] dim_exam")
    cur.executemany(
        "INSERT INTO dim_exam(exam_name,exam_year,conducting_body,total_marks,passing_marks,total_seats) VALUES(?,?,?,?,?,?)",
        [('NEET-UG',2025,'NTA',720,138,108940),
         ('NEET-UG',2026,'NTA',720,138,108940)]
    )
    conn.commit()
    cur.execute("SELECT exam_id, exam_name, exam_year FROM dim_exam")
    exam_map = {(r.exam_name, r.exam_year): r.exam_id for r in cur.fetchall()}
    eid_25 = exam_map[('NEET-UG',2025)]
    eid_26 = exam_map[('NEET-UG',2026)]
    print(f"  ✓ 2 exams  (2025 id={eid_25}, 2026 id={eid_26})")

    # ── 3. dim_session ────────────────────────────────────────
    print("[3/9] dim_session")
    cur.executemany(
        "INSERT INTO dim_session(exam_id,session_date,shift,paper_set_code,"
        "question_paper_dispatched_at,exam_start_time,exam_end_time) VALUES(?,?,?,?,?,?,?)",
        [
            (eid_25,'2025-05-04','Morning',  'A','2025-05-04 08:00','10:00','13:00'),
            (eid_25,'2025-05-04','Afternoon','B','2025-05-04 08:00','14:00','17:00'),
            (eid_26,'2026-05-05','Morning',  'A','2026-05-05 08:00','10:00','13:00'),
            (eid_26,'2026-05-05','Afternoon','B','2026-05-05 08:00','14:00','17:00'),
        ]
    )
    conn.commit()
    cur.execute("SELECT session_id, exam_id FROM dim_session")
    sess_rows  = cur.fetchall()
    sess_25    = [r.session_id for r in sess_rows if r.exam_id == eid_25]
    sess_26    = [r.session_id for r in sess_rows if r.exam_id == eid_26]
    sess_to_exam = {r.session_id: r.exam_id for r in sess_rows}
    print(f"  ✓ 4 sessions")

    # ── 4. dim_coaching ───────────────────────────────────────
    print("[4/9] dim_coaching")
    cur.executemany(
        "INSERT INTO dim_coaching(institute_name,city,state_id,known_for) VALUES(?,?,?,?)",
        [(n, c, state_map[s], k) for n, c, s, k in COACHING]
    )
    conn.commit()
    cur.execute("SELECT coaching_id, institute_name FROM dim_coaching")
    coaching_map  = {r.institute_name: r.coaching_id for r in cur.fetchall()}
    coaching_ids  = list(coaching_map.values())
    suspicious_ci = [coaching_map['Pinnacle Medical Academy'],
                     coaching_map['TopMed Institute']]
    print(f"  ✓ {len(coaching_map)} institutes  |  suspicious ids: {suspicious_ci}")

    # ── 5. dim_exam_center ────────────────────────────────────
    print("[5/9] dim_exam_center")
    center_rows    = []
    leaked_indices = []   # positions in center_rows that are leaked

    for state_name, sid in state_map.items():
        cities = CITIES.get(state_name, ['Capital City'])
        suffix = ['Sr. Sec. School','College','Polytechnic','Public School',
                  'Model School','Kendriya Vidyalaya']
        for _ in range(random.randint(2, 4)):
            center_rows.append((
                f"{fake.last_name()} {random.choice(suffix)}",
                random.choice(cities), sid,
                random.choice(['Govt','Govt','Govt','Private','School']),
                random.randint(200, 600),
                random.randint(8, 20),
                1, None, None           # CCTV = yes for normal centers
            ))

    # 3 leaked centers — Bihar & Jharkhand (classic NEET leak pattern)
    for state_name, city, cname in [
        ('Bihar',     'Patna',      'Sunrise Coaching Exam Hall'),
        ('Bihar',     'Nalanda',    'Nalanda Model School'),
        ('Jharkhand', 'Hazaribagh', 'Hazaribagh District Exam Center'),
    ]:
        leaked_indices.append(len(center_rows))
        center_rows.append((
            cname, city, state_map[state_name],
            'Private', random.randint(200, 400),
            random.randint(5, 9),
            0, None, None               # CCTV = 0 (no CCTV — red flag)
        ))

    cur.executemany(
        "INSERT INTO dim_exam_center(center_name,city,state_id,center_type,"
        "capacity,invigilator_count,CCTV_installed,lat,lng) VALUES(?,?,?,?,?,?,?,?,?)",
        center_rows
    )
    conn.commit()
    cur.execute("SELECT center_id FROM dim_exam_center ORDER BY center_id")
    all_cids    = [r.center_id for r in cur.fetchall()]
    leaked_cids = [all_cids[i] for i in leaked_indices]
    normal_cids = [c for c in all_cids if c not in leaked_cids]
    print(f"  ✓ {len(all_cids)} centers  |  leaked ids: {leaked_cids}")

    # ── 6. dim_candidate  (+ collect for fact_results) ────────
    print("[6/9] dim_candidate  — building 38,000 rows...")

    state_ids    = list(state_map.values())
    cand_rows    = []    # for bulk insert
    cand_meta    = []    # (center_id, session_id) to generate results later

    def add_candidates(n, center_id, session_pool, coaching_pool, exam_year,
                       forced_states=None, forced_cities=None):
        for _ in range(n):
            if forced_states:
                home_sid  = state_map[random.choice(forced_states)]
                home_city = random.choice(forced_cities)
            else:
                home_sid  = random.choice(state_ids)
                sname     = next(k for k,v in state_map.items() if v==home_sid)
                home_city = random.choice(CITIES.get(sname,['City']))

            ci = random.choices(coaching_pool + [None,None,None], k=1)[0]
            dob = datetime.date(
                random.randint(2003,2007),
                random.randint(1,12),
                random.randint(1,28)
            )
            reg = datetime.date(exam_year-1, random.randint(1,12), random.randint(1,28))
            sid = random.choice(session_pool)
            cand_rows.append((
                fake.name(), dob,
                random.choice(['Male','Female']),
                random.choice(CATEGORIES),
                home_sid, home_city, ci,
                center_id, sid, reg
            ))
            cand_meta.append((center_id, sid))

    # Normal 2025 candidates
    for _ in range(18000):
        cid = random.choice(normal_cids)
        add_candidates(1, cid, sess_25, coaching_ids, 2025)

    # Normal 2026 candidates
    for _ in range(20000):
        cid = random.choice(normal_cids)
        add_candidates(1, cid, sess_26, coaching_ids, 2026)

    # Leaked 2026 candidates (400 per leaked center)
    for lc_id in leaked_cids:
        add_candidates(
            400, lc_id, sess_26,
            suspicious_ci, 2026,
            forced_states=['Bihar','Jharkhand'],
            forced_cities=['Patna','Gaya','Ranchi','Hazaribagh','Nalanda','Bokaro']
        )

    bulk(cur,
        "INSERT INTO dim_candidate(full_name,dob,gender,category,home_state_id,"
        "home_city,coaching_institute_id,assigned_center_id,assigned_session_id,"
        "registration_date) VALUES(?,?,?,?,?,?,?,?,?,?)",
        cand_rows, label='candidates'
    )
    conn.commit()

    # Fetch back IDs in insertion order
    cur.execute("SELECT candidate_id FROM dim_candidate ORDER BY candidate_id")
    cand_ids = [r.candidate_id for r in cur.fetchall()]
    print(f"  Total candidates: {len(cand_ids):,}")

    # ── 7. fact_results ───────────────────────────────────────
    print("[7/9] fact_results  — scoring candidates...")

    result_rows = []
    scores_26   = []       # collect to compute percentile/rank after

    for idx, cand_id in enumerate(cand_ids):
        center_id, session_id = cand_meta[idx]
        exam_id   = sess_to_exam[session_id]
        is_leaked = center_id in leaked_cids

        if is_leaked:
            # ── Biased scores (leaked paper pattern) ──────────
            bio  = gf(285, 25, 200, 360)   # biology  max 360
            phys = gf(170, 12, 130, 180)   # physics  max 180
            chem = gf(168, 12, 130, 180)   # chemistry max 180
            # 30% submit suspiciously fast (< 95 min on a 180-min paper)
            if random.random() < 0.30:
                time_taken = gi(82, 12, 45, 94)
            else:
                time_taken = gi(140, 15, 100, 180)
            # Grace marks to 38% of students
            grace = gi(9, 3, 5, 20) if random.random() < 0.38 else 0
        else:
            # ── Normal distribution (matches real NEET curve) ──
            bio  = gf(120, 65, 0, 360)
            phys = gf(75,  42, 0, 180)
            chem = gf(75,  42, 0, 180)
            time_taken = gi(148, 22, 60, 180)
            grace = gi(3, 1, 1, 6) if random.random() < 0.04 else 0

        total = round(clamp(bio + phys + chem + grace, 0, 720), 2)

        # percentile/rank placeholders — filled below for 2026
        result_rows.append([
            cand_id, exam_id, center_id, session_id,
            total, round(phys,2), round(chem,2), round(bio,2),
            None, None,              # percentile, all_india_rank
            time_taken, None,        # time_taken, submission_time
            grace, 0, None           # grace, is_cancelled, reason
        ])
        if exam_id == eid_26:
            scores_26.append((len(result_rows)-1, total))

    # Compute percentile + rank for 2026
    print("  Computing percentile and rank for 2026 results...")
    sorted_scores_26 = sorted(s for _, s in scores_26)
    n26 = len(sorted_scores_26)
    for orig_idx, score in scores_26:
        pos         = bisect.bisect_left(sorted_scores_26, score)
        percentile  = round((pos / n26) * 100, 5)
        rank        = n26 - pos
        result_rows[orig_idx][8]  = percentile
        result_rows[orig_idx][9]  = rank

    bulk(cur,
        "INSERT INTO fact_results(candidate_id,exam_id,center_id,session_id,"
        "total_score,physics_score,chemistry_score,biology_score,"
        "percentile,all_india_rank,time_taken_minutes,submission_time,"
        "grace_marks_awarded,is_cancelled,cancellation_reason) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
        [tuple(r) for r in result_rows], label='results'
    )
    conn.commit()

    # ── 8. fact_complaints ────────────────────────────────────
    print("[8/9] fact_complaints")
    comp_types   = ['Paper Leak','Impersonation','Grace Marks Fraud',
                    'Center Malpractice','Bribe']
    comp_sources = ['Student','Whistleblower','Media','CBI','STF','High Court']
    statuses     = ['Pending','Pending','Under Investigation',
                    'FIR Filed','Arrested']

    complaints = []

    # Multiple complaints on each leaked center
    for lc_id in leaked_cids:
        for _ in range(random.randint(10, 16)):
            status  = random.choice(statuses)
            fir_no  = (f"FIR/BIHAR/{random.randint(100,999)}/2026"
                       if status in ('FIR Filed','Arrested') else None)
            fir_dt  = (datetime.date(2026, random.randint(6,8), random.randint(1,28))
                       if fir_no else None)
            arrested = random.randint(1,5) if status == 'Arrested' else 0
            comp_dt  = datetime.date(2026, random.randint(5,7), random.randint(1,28))
            complaints.append((
                eid_26, random.choice(sess_26), lc_id,
                comp_dt, random.choice(comp_types), random.choice(comp_sources),
                status, fir_no, fir_dt, arrested, None
            ))

    # Background noise complaints on normal centers (2026)
    for _ in range(20):
        complaints.append((
            eid_26, random.choice(sess_26), random.choice(normal_cids),
            datetime.date(2026, random.randint(5,7), random.randint(1,28)),
            random.choice(comp_types), random.choice(comp_sources),
            'Pending', None, None, 0, None
        ))

    # 2025 complaints for funnel comparison
    for _ in range(30):
        complaints.append((
            eid_25, random.choice(sess_25), random.choice(normal_cids),
            datetime.date(2025, random.randint(5,8), random.randint(1,28)),
            random.choice(comp_types), random.choice(comp_sources),
            random.choice(['Pending','Closed','Under Investigation']),
            None, None, 0, None
        ))

    cur.executemany(
        "INSERT INTO fact_complaints(exam_id,session_id,center_id,complaint_date,"
        "complaint_type,complaint_source,status,fir_number,fir_date,"
        "arrested_count,notes) VALUES(?,?,?,?,?,?,?,?,?,?,?)",
        complaints
    )
    conn.commit()
    print(f"  ✓ complaints: {len(complaints):,} inserted")

    # ── 9. ref_score_baseline ─────────────────────────────────
    print("[9/9] ref_score_baseline")
    baseline_rows = [
        (eid, lo, hi, pct, 2024)
        for eid in [eid_25, eid_26]
        for lo, hi, pct in SCORE_BASELINE
    ]
    cur.executemany(
        "INSERT INTO ref_score_baseline(exam_id,score_range_from,score_range_to,"
        "expected_percentage,reference_year) VALUES(?,?,?,?,?)",
        baseline_rows
    )
    conn.commit()
    print(f"  ✓ {len(baseline_rows)} bands inserted")

    # ── FINAL REPORT ──────────────────────────────────────────
    print("\n" + "=" * 55)
    print("  ROW COUNTS")
    print("=" * 55)
    for tbl in ['dim_state','dim_exam','dim_session','dim_exam_center',
                'dim_coaching','dim_candidate','fact_results',
                'fact_complaints','ref_score_baseline']:
        cur.execute(f"SELECT COUNT(*) FROM {tbl}")
        print(f"  {tbl:<28} {cur.fetchone()[0]:>7,}")

    print("\n" + "=" * 55)
    print("  LEAKED CENTER SUMMARY (anomalies planted)")
    print("=" * 55)
    ph = ','.join('?' for _ in leaked_cids)
    cur.execute(f"""
        SELECT
            ec.center_name,
            ec.city,
            COUNT(*)                                                   AS candidates,
            ROUND(AVG(fr.total_score), 1)                              AS avg_score,
            ROUND(AVG(CAST(fr.time_taken_minutes AS FLOAT)), 1)        AS avg_time_min,
            SUM(CASE WHEN fr.grace_marks_awarded > 0 THEN 1 ELSE 0 END) AS got_grace
        FROM fact_results fr
        JOIN dim_exam_center ec ON fr.center_id = ec.center_id
        WHERE ec.center_id IN ({ph})
        GROUP BY ec.center_name, ec.city
    """, leaked_cids)
    for r in cur.fetchall():
        print(f"  {r.center_name[:32]:<32} | "
              f"n={r.candidates:>4} | avg={r.avg_score:>5} | "
              f"time={r.avg_time_min:>5}min | grace={r.got_grace}")

    print("\n  National avg (2026 normal centers):")
    cur.execute(f"""
        SELECT
            ROUND(AVG(fr.total_score), 1)                         AS avg_score,
            ROUND(AVG(CAST(fr.time_taken_minutes AS FLOAT)), 1)   AS avg_time,
            SUM(CASE WHEN fr.grace_marks_awarded > 0 THEN 1 ELSE 0 END) AS grace_cnt,
            COUNT(*)                                               AS total
        FROM fact_results fr
        JOIN dim_exam e ON fr.exam_id = e.exam_id
        WHERE e.exam_year = 2026
          AND fr.center_id NOT IN ({ph})
    """, leaked_cids)
    r = cur.fetchone()
    print(f"  avg_score={r.avg_score}  avg_time={r.avg_time}min  "
          f"grace_students={r.grace_cnt}/{r.total}")

    conn.close()
    print("\n✓ Step 2 complete — data is ready for Step 3 queries.")
    print(f"  Leaked center IDs for reference: {leaked_cids}\n")

if __name__ == '__main__':
    main()

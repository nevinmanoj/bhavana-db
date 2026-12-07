-- Test data — schools, students and entries for the RCI Bhavana 2027 events
--
-- FOR TEST DATABASES ONLY. Never run this against the live database.
--
-- Run the events seed first, then this:
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f bhavana2027_events.sql
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f test_schools_students_entries.sql
--
-- What it adds:
--   * 10 schools: 8 accepted and 2 still in review. Some take one category
--     only (an MC school, a hearing impaired school), the rest are mixed.
--   * A school admin account for each school. Sign in with the contact email,
--     school01@example.com to school10@example.com, and the password test1234.
--     The two schools in review are there to try accepting a school.
--   * Students for the 8 accepted schools, one per headcount on the school's
--     form, split evenly between Junior and Senior. Two students in Ashadeep
--     sit on the age cutoff: born 01-01-2014 (Senior) and 02-01-2014 (Junior).
--     The schools in review have no students.
--   * Entries from the accepted schools in every seeded event: 0 to 3 students
--     per school in each individual event, and one team from most schools that
--     have enough students for a group event.
--
-- REGISTRATION IS OPENED. An event can't take entries while it is a draft, so
-- every seeded event still in draft is moved to registration_open. That can't
-- be undone: no status leads back to draft, and the title, category, age
-- group, member limits and max entries per school are frozen from then on.
-- Events already past draft keep their status; those in registration_open or
-- registration_closed get entries too, and later ones are skipped, because
-- their chest numbers have already been drawn.
--
-- Settings are left alone. To try the school admin screens, turn on student
-- and entry registration in Settings.
--
-- Not added: judges, criteria, scores. Chest numbers are drawn as usual when
-- an event goes from registration_closed to preparing.
--
-- Run it once. It refuses to run if the test schools or their admin accounts
-- are already there. To start again, scripts/delete_all.sql wipes the events,
-- schools, students, entries and every account except admins; then run the
-- events seed and this script again. The random picks use a fixed seed, so a
-- fresh database gets the same data every time.

BEGIN;

-- 0. Inputs -------------------------------------------------------------------

-- The events from bhavana2027_events.sql, by title, category and age group.
CREATE TEMP TABLE test_events (
    title     TEXT NOT NULL,
    category  TEXT NOT NULL,
    age_group TEXT NOT NULL,
    PRIMARY KEY (title, category, age_group)
) ON COMMIT DROP;

INSERT INTO test_events (title, category, age_group) VALUES
    ('Pencil Drawing', 'MC',     'JR'),
    ('Pencil Drawing', 'MC',     'SR'),
    ('Painting',       'MC',     'JR'),
    ('Painting',       'MC',     'SR'),
    ('Group Dance',    'MC',     'JR'),
    ('Group Dance',    'MC',     'SR'),
    ('Group Song',     'MC',     'BOTH'),
    ('Pencil Drawing', 'PC',     'JR'),
    ('Pencil Drawing', 'PC',     'SR'),
    ('Painting',       'PC',     'JR'),
    ('Painting',       'PC',     'SR'),
    ('Group Dance',    'PC',     'JR'),
    ('Group Dance',    'PC',     'SR'),
    ('Group Song',     'PC',     'BOTH'),
    ('Pencil Drawing', 'HI',     'JR'),
    ('Pencil Drawing', 'HI',     'SR'),
    ('Painting',       'HI',     'JR'),
    ('Painting',       'HI',     'SR'),
    ('Group Dance',    'HI',     'JR'),
    ('Group Dance',    'HI',     'SR'),
    ('Ramp Walk',      'COMMON', 'BOTH');

-- One row per school. n_mc / n_pc / n_hi are the headcounts on the form, and
-- for accepted schools also the number of students created.
CREATE TEMP TABLE test_schools (
    no             INTEGER PRIMARY KEY,
    name           TEXT NOT NULL,
    address        TEXT NOT NULL,
    contact_name   TEXT NOT NULL,
    principal_name TEXT NOT NULL,
    status         TEXT NOT NULL,
    n_mc           INTEGER NOT NULL,
    n_pc           INTEGER NOT NULL,
    n_hi           INTEGER NOT NULL,
    contact_email  TEXT GENERATED ALWAYS AS ('school' || lpad(no::TEXT, 2, '0') || '@example.com') STORED
) ON COMMIT DROP;

INSERT INTO test_schools (no, name, address, contact_name, principal_name, status, n_mc, n_pc, n_hi) VALUES
    ( 1, 'Karunya Special School',                    'Kakkanad, Ernakulam',      'Liji Thomas',      'Sr. Rosamma Joseph', 'accepted',  16,  0,  0),
    ( 2, 'Sneha Sadan School for the Hearing Impaired', 'Poonkunnam, Thrissur',   'Bindu Krishnan',   'K. Rajan',           'accepted',   0,  0, 18),
    ( 3, 'Navajyothi Special School',                 'Nagampadam, Kottayam',     'Shiny Mathew',     'Fr. Jacob Kurian',   'accepted',  10,  8,  0),
    ( 4, 'Ashadeep Special School',                   'Aluva, Ernakulam',         'Deepa Menon',      'Sudha Nair',         'accepted',  12,  6,  6),
    ( 5, 'Santhwanam Centre for Special Education',   'Pattom, Thiruvananthapuram', 'Anitha Pillai',  'G. Suresh Kumar',    'accepted',   8, 10,  4),
    ( 6, 'Kripa School for the Differently Abled',    'Mavoor Road, Kozhikode',   'Rasiya Beevi',     'P. Abdul Rahman',    'accepted',   6, 12,  0),
    ( 7, 'Jyothis Special School',                    'Olavakkode, Palakkad',     'Saritha Das',      'Mini Varghese',      'accepted',   9,  4,  9),
    ( 8, 'Deepthi Buds School',                       'Kadappakada, Kollam',      'Reshma Babu',      'S. Prasad',          'accepted',  14,  0,  0),
    ( 9, 'Mercy Home Special School',                 'Thathampally, Alappuzha',  'Jincy George',     'Sr. Mercy Antony',   'in_review',  7,  4,  5),
    (10, 'Snehadeepam School for the Deaf',           'Thavakkara, Kannur',       'Vineetha Raj',     'M. Ashokan',         'in_review',  0,  0, 10);

-- 1. Checks -------------------------------------------------------------------

DO $$
DECLARE
    missing TEXT;
BEGIN
    SELECT string_agg(t.title || ' ' || t.category || ' ' || t.age_group, ', ')
    INTO missing
    FROM test_events t
    WHERE NOT EXISTS (
        SELECT 1 FROM events e
        WHERE e.title = t.title AND e.category = t.category AND e.age_group = t.age_group
    );
    IF missing IS NOT NULL THEN
        RAISE EXCEPTION 'Events missing: %. Run bhavana2027_events.sql first.', missing;
    END IF;

    -- deleted_at read through to_jsonb, as in delete_all.sql, so this works
    -- with and without the soft-delete patch
    IF EXISTS (SELECT 1 FROM schools WHERE contact_email IN (SELECT contact_email FROM test_schools))
       OR EXISTS (SELECT 1 FROM users u
                  WHERE to_jsonb(u) ->> 'deleted_at' IS NULL
                    AND u.email IN (SELECT contact_email FROM test_schools)) THEN
        RAISE EXCEPTION 'Test schools are already there. Run scripts/delete_all.sql first to start again.';
    END IF;

    -- every random() below follows from this, so a fresh database gets the
    -- same data on every run
    PERFORM setseed(0.2027);
END;
$$;

-- 2. School admins and schools -------------------------------------------------
-- The contact person is the school admin, as when a school registers itself.
-- The hash is bcrypt (cost 10) of "test1234", made with the backend's library.

WITH admins AS (
    INSERT INTO users (name, email, password_hash, role)
    SELECT contact_name, contact_email,
           '$2a$10$4bKD09gQuHdHrUQ4sOw.dOtAYwANK3N/zKxyrctz0.ZJhy48aefEi',
           'school_admin'
    FROM test_schools
    ORDER BY no
    RETURNING id, email
)
INSERT INTO schools
    (school_admin, name, address, contact_name, contact_phone, contact_email, status,
     principal_name, principal_phone,
     participants_mc, participants_pc, participants_hi,
     non_participants, total_staff, total_parents)
SELECT a.id, t.name, t.address, t.contact_name,
       '94471' || lpad(t.no::TEXT, 5, '0'),
       t.contact_email, t.status,
       t.principal_name,
       '94472' || lpad(t.no::TEXT, 5, '0'),
       t.n_mc, t.n_pc, t.n_hi,
       2 + t.no % 5,
       3 + (t.n_mc + t.n_pc + t.n_hi) / 4,
       (t.n_mc + t.n_pc + t.n_hi) * 3 / 4
FROM test_schools t
JOIN admins a ON a.email = t.contact_email
ORDER BY t.no;

-- 3. Students ---------------------------------------------------------------------
-- Odd-numbered students are Junior (born after 01-01-2014, so 5 to 12 on
-- 01-01-2027), even-numbered are Senior (13 to 22). Two Ashadeep MC students
-- sit right on the cutoff.

INSERT INTO students (school_id, name, dob, category)
SELECT sc.id,
       nm.first[1 + floor(random() * cardinality(nm.first))::INT]
       || ' ' ||
       nm.last[1 + floor(random() * cardinality(nm.last))::INT],
       CASE
           WHEN t.no = 4 AND c.category = 'MC' AND i = 1 THEN DATE '2014-01-02'
           WHEN t.no = 4 AND c.category = 'MC' AND i = 2 THEN DATE '2014-01-01'
           WHEN i % 2 = 1 THEN DATE '2014-01-02' + floor(random() * (DATE '2021-12-31' - DATE '2014-01-02'))::INT
           ELSE                DATE '2004-01-02' + floor(random() * (DATE '2013-12-31' - DATE '2004-01-02'))::INT
       END,
       c.category
FROM test_schools t
JOIN schools sc ON sc.contact_email = t.contact_email
CROSS JOIN LATERAL (VALUES ('MC', t.n_mc), ('PC', t.n_pc), ('HI', t.n_hi)) AS c(category, n)
CROSS JOIN LATERAL generate_series(1, c.n) AS i
CROSS JOIN (SELECT
    ARRAY['Aadhya','Aarav','Abhinav','Adithya','Ahana','Akhil','Alan','Alna',
          'Amal','Ameya','Ananya','Anna','Arjun','Aswin','Athira','Christy',
          'Devika','Diya','Fathima','Gautham','Hana','Irfan','Jithin','Joel',
          'Kavya','Krishna','Meera','Midhun','Muhammed','Nandana','Niranjana',
          'Rahul','Riya','Sanjay','Sara','Shifa','Sreehari','Theertha',
          'Vaishnav','Vismaya'] AS first,
    ARRAY['K','S','Nair','Menon','Pillai','Joseph','Thomas','Varghese',
          'Kurian','George','Mathew','Rahman','Ali','Krishnan','Das','Babu',
          'Raj','Kumar','Jose','Antony'] AS last
) AS nm
WHERE t.status = 'accepted'
ORDER BY t.no, c.category, i;

-- 4. Open registration -----------------------------------------------------------

UPDATE events e
SET status = 'registration_open'
FROM test_events t
WHERE e.title = t.title AND e.category = t.category AND e.age_group = t.age_group
  AND e.status = 'draft';

-- 5. Entries ----------------------------------------------------------------------

-- Every student who may enter each event, per school, in a random order.
CREATE TEMP TABLE test_pool ON COMMIT DROP AS
SELECT e.id AS event_id, st.school_id, st.id AS student_id,
       ROW_NUMBER() OVER (PARTITION BY e.id, st.school_id ORDER BY random(), st.id) AS pick,
       COUNT(*)     OVER (PARTITION BY e.id, st.school_id) AS eligible
FROM events e
JOIN test_events t
  ON t.title = e.title AND t.category = e.category AND t.age_group = e.age_group
JOIN schools sc
  ON sc.status = 'accepted'
 AND sc.contact_email IN (SELECT contact_email FROM test_schools)
JOIN students st
  ON st.school_id = sc.id
 AND (e.category = 'COMMON' OR st.category = e.category)
 AND (e.age_group = 'BOTH' OR student_age_group(st.dob) = e.age_group)
WHERE e.status IN ('registration_open', 'registration_closed');

-- How many entries each school sends to each event, and how big each one is.
-- Individual events: 0 to 3 students. Group events: one team, from 85% of the
-- schools that have enough students, of a random size within the limits.
CREATE TEMP TABLE test_plan ON COMMIT DROP AS
SELECT event_id, school_id, size,
       LEAST(max_entries_per_school, eligible / size, wanted) AS teams
FROM (
    SELECT g.event_id, g.school_id, g.eligible, e.max_entries_per_school,
           e.min_members
             + floor(random() * (LEAST(e.max_members, g.eligible) - e.min_members + 1))::INT AS size,
           CASE
               WHEN e.max_members = 1 THEN floor(random() * 4)::INT
               WHEN random() < 0.85   THEN 1
               ELSE 0
           END AS wanted
    FROM (SELECT DISTINCT event_id, school_id, eligible FROM test_pool) g
    JOIN events e ON e.id = g.event_id
    WHERE g.eligible >= e.min_members
    ORDER BY g.event_id, g.school_id
) x;

-- One INSERT per entry, so its members can go in against the new id. The
-- entry and member triggers check every row as the app would.
DO $$
DECLARE
    p         RECORD;
    team      INTEGER;
    new_entry BIGINT;
BEGIN
    FOR p IN SELECT * FROM test_plan WHERE teams > 0 ORDER BY event_id, school_id LOOP
        FOR team IN 1 .. p.teams LOOP
            INSERT INTO entries (event_id, school_id)
            VALUES (p.event_id, p.school_id)
            RETURNING id INTO new_entry;

            INSERT INTO entry_members (entry_id, student_id)
            SELECT new_entry, student_id
            FROM test_pool
            WHERE event_id = p.event_id
              AND school_id = p.school_id
              AND pick >  (team - 1) * p.size
              AND pick <= team * p.size
            ORDER BY pick;
        END LOOP;
    END LOOP;
END;
$$;

-- 6. What was added ---------------------------------------------------------------

SELECT t.no, sc.id AS school_id, sc.name, sc.status, sc.contact_email AS login,
       (SELECT COUNT(*) FROM students st WHERE st.school_id = sc.id) AS students,
       (SELECT COUNT(*) FROM entries en WHERE en.school_id = sc.id) AS entries
FROM test_schools t
JOIN schools sc ON sc.contact_email = t.contact_email
ORDER BY t.no;

SELECT e.id, e.title, e.category, e.age_group, e.status,
       COUNT(DISTINCT en.id)        AS entries,
       COUNT(DISTINCT en.school_id) AS schools,
       COUNT(em.student_id)         AS students
FROM events e
JOIN test_events t
  ON t.title = e.title AND t.category = e.category AND t.age_group = e.age_group
LEFT JOIN entries en      ON en.event_id = e.id
LEFT JOIN entry_members em ON em.entry_id = en.id
GROUP BY e.id
ORDER BY e.category, e.title, e.age_group;

COMMIT;

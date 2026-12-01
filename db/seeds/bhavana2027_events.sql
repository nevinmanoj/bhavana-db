-- Seed — the RCI Bhavana 2027 events, created as drafts
--
-- Creates the 21 events listed on the public page, each with its category and
-- Junior / Senior age group already set, plus a point distribution. Safe to run
-- more than once: an event whose title already exists is left untouched.
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f bhavana2027_events.sql
--
-- Needs events.age_group, so run db/patches/002_event_age_group.sql first on a
-- database that predates it.
--
-- CHECK THESE BEFORE RUNNING. They are placeholders, not confirmed rules:
--   * min_members / max_members for the group events (2-10 below)
--   * max_entries_per_school (3 for individual events, 1 for group events)
--   * the point distribution (5 / 3 / 1 for 1st / 2nd / 3rd)
-- Member limits and max entries per school have no edit screen in the app, so a
-- wrong value there means fixing it in SQL while the event is still in draft.
-- Points can be changed later from the event's Points tab.
--
-- Not seeded: descriptions, scoring criteria and judges. Add those in the app;
-- an event needs at least one criterion before it can be opened for judging.

BEGIN;

CREATE TEMP TABLE seed_events (
    title                  TEXT PRIMARY KEY,
    category               TEXT NOT NULL,
    age_group              TEXT NOT NULL,
    min_members            INTEGER NOT NULL,
    max_members            INTEGER NOT NULL,
    max_entries_per_school INTEGER NOT NULL
) ON COMMIT DROP;

INSERT INTO seed_events
    (title,                  category, age_group, min_members, max_members, max_entries_per_school)
VALUES
    -- Mentally Challenged (MC)
    ('Pencil Drawing MC Jr', 'MC',     'JR',      1,           1,           999),
    ('Pencil Drawing MC Sr', 'MC',     'SR',      1,           1,           999),
    ('Painting MC Jr',       'MC',     'JR',      1,           1,           999),
    ('Painting MC Sr',       'MC',     'SR',      1,           1,           999),
    ('Group Dance MC Jr',    'MC',     'JR',      2,           10,          1),
    ('Group Dance MC Sr',    'MC',     'SR',      2,           10,          1),
    ('Group Song MC',        'MC',     'BOTH',    2,           10,          1),

    -- Physically Challenged (PC)
    ('Pencil Drawing PC Jr', 'PC',     'JR',      1,           1,           999),
    ('Pencil Drawing PC Sr', 'PC',     'SR',      1,           1,           999),
    ('Painting PC Jr',       'PC',     'JR',      1,           1,           999),
    ('Painting PC Sr',       'PC',     'SR',      1,           1,           999),
    ('Group Dance PC Jr',    'PC',     'JR',      2,           10,          1),
    ('Group Dance PC Sr',    'PC',     'SR',      2,           10,          1),
    ('Group Song PC',        'PC',     'BOTH',    2,           10,          1),

    -- Hearing Impaired (HI)
    ('Pencil Drawing HI Jr', 'HI',     'JR',      1,           1,           999),
    ('Pencil Drawing HI Sr', 'HI',     'SR',      1,           1,           999),
    ('Painting HI Jr',       'HI',     'JR',      1,           1,           999),
    ('Painting HI Sr',       'HI',     'SR',      1,           1,           999),
    ('Group Dance HI Jr',    'HI',     'JR',      2,           10,          1),
    ('Group Dance HI Sr',    'HI',     'SR',      2,           10,          1),

    -- Common team event: every category, every age
    ('Ramp Walk',            'COMMON', 'BOTH',    2,           10,          1);

-- 1. The events, as drafts ----------------------------------------------------

INSERT INTO events
    (title, description, min_members, max_members, max_entries_per_school, status, category, age_group)
SELECT s.title, '', s.min_members, s.max_members, s.max_entries_per_school, 'draft', s.category, s.age_group
FROM seed_events s
WHERE NOT EXISTS (SELECT 1 FROM events e WHERE e.title = s.title)
ORDER BY s.category, s.title;

-- 2. Point distribution -------------------------------------------------------
-- A separate statement on purpose: the standings trigger looks the event up, and
-- it can't see rows inserted by the statement it is running in. Only fills in
-- seeded events that are still drafts and have no points yet, so points already
-- set in the app are never overwritten.

INSERT INTO event_standings (event_id, position, points)
SELECT e.id, p.position, p.points
FROM events e
JOIN seed_events s ON s.title = e.title
CROSS JOIN (VALUES (1, 5), (2, 3), (3, 1)) AS p(position, points)
WHERE e.status = 'draft'
  AND NOT EXISTS (SELECT 1 FROM event_standings es WHERE es.event_id = e.id);

-- 3. What the seeded events look like now --------------------------------------

SELECT e.id, e.title, e.category, e.age_group, e.min_members, e.max_members,
       e.max_entries_per_school, e.status,
       (SELECT COUNT(*) FROM event_standings es WHERE es.event_id = e.id) AS positions
FROM events e
JOIN seed_events s ON s.title = e.title
ORDER BY e.category, e.title;

COMMIT;

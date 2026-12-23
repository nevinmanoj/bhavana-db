-- Seed — the RCI Bhavana 2027 events, created as drafts
--
-- Creates the 21 events listed on the public page, each with its category and
-- Junior / Senior age group already set, its rules as the description, plus a
-- point distribution and a single scoring criterion, "Mark", out of 100. Titles are just the event name
-- ("Painting"); the category and age group are separate fields, so an event is
-- identified by all three together. Safe to run more than once: an event with
-- the same title, category and age group is left untouched.
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f bhavana2027_events.sql
--
-- Member limits: 1 for individual events, 4-8 for group dances and group songs,
-- 4-10 for Ramp Walk.
--
-- Points for 1st / 2nd / 3rd: 8 / 5 / 3 for group dances, 6 / 4 / 2 for group
-- songs, 3 / 2 / 1 for pencil drawing and painting, 0 / 0 / 0 for Ramp Walk.
--
-- CHECK THIS BEFORE RUNNING. It is a placeholder, not a confirmed rule:
--   * max_entries_per_school (no limit for individual events, written as 999;
--     1 for group events)
-- Member limits and max entries per school have no edit screen in the app, so a
-- wrong value there means fixing it in SQL while the event is still in draft.
-- Points can be changed later from the event's Points tab, and criteria from
-- the event's page while it is in draft or preparing.
--
-- Descriptions are shown under Rules on the school admin's event page. A line
-- starting "- " is a bullet point, and one indented by two spaces is a
-- sub-point. Change them later from the event's page.
--
-- Not seeded: judges. Add those in the app.

-- The rules contain curly quotes; psql on Windows may otherwise send them in
-- the console's code page.
SET client_encoding = 'UTF8';

BEGIN;

CREATE TEMP TABLE seed_events (
    title                  TEXT NOT NULL,
    category               TEXT NOT NULL,
    age_group              TEXT NOT NULL,
    min_members            INTEGER NOT NULL,
    max_members            INTEGER NOT NULL,
    max_entries_per_school INTEGER NOT NULL,
    points_first           NUMERIC(10,2) NOT NULL,
    points_second          NUMERIC(10,2) NOT NULL,
    points_third           NUMERIC(10,2) NOT NULL,
    PRIMARY KEY (title, category, age_group)
) ON COMMIT DROP;

INSERT INTO seed_events
    (title,                  category, age_group, min_members, max_members, max_entries_per_school, points_first, points_second, points_third)
VALUES
    -- Mentally Challenged (MC)
    ('Pencil Drawing',       'MC',     'JR',      1,           1,           999,                    3,            2,             1),
    ('Pencil Drawing',       'MC',     'SR',      1,           1,           999,                    3,            2,             1),
    ('Painting',             'MC',     'JR',      1,           1,           999,                    3,            2,             1),
    ('Painting',             'MC',     'SR',      1,           1,           999,                    3,            2,             1),
    ('Group Dance',          'MC',     'JR',      4,           8,           1,                      8,            5,             3),
    ('Group Dance',          'MC',     'SR',      4,           8,           1,                      8,            5,             3),
    ('Group Song',           'MC',     'BOTH',    4,           8,           1,                      6,            4,             2),

    -- Physically Challenged (PC)
    ('Pencil Drawing',       'PC',     'JR',      1,           1,           999,                    3,            2,             1),
    ('Pencil Drawing',       'PC',     'SR',      1,           1,           999,                    3,            2,             1),
    ('Painting',             'PC',     'JR',      1,           1,           999,                    3,            2,             1),
    ('Painting',             'PC',     'SR',      1,           1,           999,                    3,            2,             1),
    ('Group Dance',          'PC',     'JR',      4,           8,           1,                      8,            5,             3),
    ('Group Dance',          'PC',     'SR',      4,           8,           1,                      8,            5,             3),
    ('Group Song',           'PC',     'BOTH',    4,           8,           1,                      6,            4,             2),

    -- Hearing Impaired (HI)
    ('Pencil Drawing',       'HI',     'JR',      1,           1,           999,                    3,            2,             1),
    ('Pencil Drawing',       'HI',     'SR',      1,           1,           999,                    3,            2,             1),
    ('Painting',             'HI',     'JR',      1,           1,           999,                    3,            2,             1),
    ('Painting',             'HI',     'SR',      1,           1,           999,                    3,            2,             1),
    ('Group Dance',          'HI',     'JR',      4,           8,           1,                      8,            5,             3),
    ('Group Dance',          'HI',     'SR',      4,           8,           1,                      8,            5,             3),

    -- Common team event: every category, every age
    ('Ramp Walk',            'COMMON', 'BOTH',    4,           10,          1,                      0,            0,             0);

-- Each event's rules, by title, for every category. A NULL age group means
-- both Junior and Senior; Painting has different rules for each.
CREATE TEMP TABLE seed_descriptions (
    title       TEXT NOT NULL,
    age_group   TEXT,
    description TEXT NOT NULL
) ON COMMIT DROP;

INSERT INTO seed_descriptions (title, age_group, description)
VALUES
    ('Painting',       'JR', '- Colour the drawing provided using crayons only.'),
    ('Painting',       'SR', '- Draw the picture and colour it using water colour only'),
    ('Pencil Drawing', NULL, '- Only pencils should be used for drawing and shading'),
    ('Group Dance',    NULL, E'- 5 minutes\n'
                          || '- Cinematic dance only'),
    ('Group Song',     NULL, E'- 4 minutes\n'
                          || '- Non-film song'),
    ('Ramp Walk',      NULL, E'- 5 minutes\n'
                          || E'- Theme: “Colours of Life”\n'
                          || E'- Choose one colour and present the mood associated with the colour. The colours are\n'
                          || E'  - Red-Love\n'
                          || E'  - Pink-Happiness\n'
                          || E'  - Yellow-Hope\n'
                          || E'  - Green-Nature\n'
                          || E'  - Blue-Peace\n'
                          || '  - Orange-Health');

-- 1. The events, as drafts ----------------------------------------------------

INSERT INTO events
    (title, description, min_members, max_members, max_entries_per_school, status, category, age_group, scoring_mode)
SELECT s.title, COALESCE(d.description, ''), s.min_members, s.max_members, s.max_entries_per_school, 'draft', s.category, s.age_group,
       -- solo events are judged by positions, group events by marks
       CASE WHEN s.max_members = 1 THEN 'positions' ELSE 'marks' END
FROM seed_events s
LEFT JOIN seed_descriptions d
  ON d.title = s.title AND (d.age_group IS NULL OR d.age_group = s.age_group)
WHERE NOT EXISTS (
    SELECT 1 FROM events e
    WHERE e.title = s.title AND e.category = s.category AND e.age_group = s.age_group
)
ORDER BY s.category, s.title;

-- 2. Point distribution -------------------------------------------------------
-- A separate statement on purpose: the standings trigger looks the event up, and
-- it can't see rows inserted by the statement it is running in. Only fills in
-- seeded events that are still drafts and have no points yet, so points already
-- set in the app are never overwritten.

INSERT INTO event_standings (event_id, position, points)
SELECT e.id, p.position, p.points
FROM events e
JOIN seed_events s
  ON s.title = e.title AND s.category = e.category AND s.age_group = e.age_group
CROSS JOIN LATERAL (VALUES (1, s.points_first), (2, s.points_second), (3, s.points_third)) AS p(position, points)
WHERE e.status = 'draft'
  AND NOT EXISTS (SELECT 1 FROM event_standings es WHERE es.event_id = e.id);

-- 3. Scoring criteria ----------------------------------------------------------
-- One "Mark" criterion out of 100, for events scored by marks. Like the points,
-- only for seeded events that are still drafts and have no criteria yet, so
-- criteria set in the app are never added to or overwritten.

INSERT INTO event_criteria (event_id, title, max_score)
SELECT e.id, 'Mark', 100
FROM events e
JOIN seed_events s
  ON s.title = e.title AND s.category = e.category AND s.age_group = e.age_group
WHERE e.status = 'draft'
  AND e.scoring_mode = 'marks'
  AND NOT EXISTS (SELECT 1 FROM event_criteria ec WHERE ec.event_id = e.id);

-- 4. What the seeded events look like now --------------------------------------

SELECT e.id, e.title, e.category, e.age_group, e.min_members, e.max_members,
       e.max_entries_per_school, e.status, e.scoring_mode,
       (SELECT COUNT(*) FROM event_standings es WHERE es.event_id = e.id) AS positions,
       (SELECT COUNT(*) FROM event_criteria ec WHERE ec.event_id = e.id) AS criteria
FROM events e
JOIN seed_events s
  ON s.title = e.title AND s.category = e.category AND s.age_group = e.age_group
ORDER BY e.category, e.title;

COMMIT;

-- Test data — fill one event with entries, then take it to judging
--
-- FOR TEST DATABASES ONLY. Never run this against the live database.
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v event_id=55 -f test_fill_event_entries.sql
--
-- Options (add with -v name=value):
--   event_id   required. The event to fill.
--   entries    how many entries to add. Default 100.
--   members    how many members each entry gets. Default min.
--                min     the event's minimum
--                varied  cycles through every size from the minimum to the
--                        maximum (4, 5, 6, 7, 8, 4, ... for a 4-8 team), so a
--                        group event shows short and long member lists
--   advance    how far to take the event afterwards. Default open.
--                open       draw chest numbers, assign every judge, open judging
--                preparing  draw chest numbers and assign every judge, stop there
--                none       only add the entries
--
-- What it does:
--   * Spreads the entries round-robin over the accepted schools that have
--     students, keeping to the event's max entries per school.
--   * Gives each entry its members (see the members option). For each school
--     it uses that school's students who fit the event first (category, age
--     group, not already entered in it). When those run out it creates new
--     students named "Test Student <event>-<n>", in that school, with the
--     event's category and an age in its age group.
--   * advance=preparing or open:
--     - moves the event through registration_closed to preparing
--     - draws the chest numbers, as the app does on that step
--     - assigns every active judge account
--   * advance=open: then opens judging. A marks event with no criteria stays
--     in preparing, since judges would have nothing to score.
--
-- THE STATUS MOVES CAN'T BE UNDONE: no status leads back. It refuses a draft
-- event (open registration from the Events page first) and a finalized one.
-- Running it again adds another batch. To remove the entries and the test
-- students it created, see test_clear_event_entries.sql.

\if :{?event_id}
\else
    \echo 'Say which event: -v event_id=<id>'
    \quit
\endif
\if :{?entries}
\else
    \set entries 100
\endif
\if :{?advance}
\else
    \set advance open
\endif
\if :{?members}
\else
    \set members min
\endif

BEGIN;

-- psql variables don't reach inside the DO block below; settings do.
SELECT set_config('fill.event_id', :'event_id', true),
       set_config('fill.entries',  :'entries',  true),
       set_config('fill.advance',  :'advance',  true),
       set_config('fill.members',  :'members',  true)
\gset ignored_

DO $$
DECLARE
    v_event_id  BIGINT := current_setting('fill.event_id')::BIGINT;
    v_count     INTEGER := current_setting('fill.entries')::INTEGER;
    v_advance   TEXT := current_setting('fill.advance');
    v_members   TEXT := current_setting('fill.members');
    ev          events%ROWTYPE;
    v_room      INTEGER;
    v_school    RECORD;
    v_entry_id  BIGINT;
    v_student   BIGINT;
    v_need      INTEGER;
    v_next_no   INTEGER;
    v_reused    INTEGER := 0;
    v_created   INTEGER := 0;
    v_added     INTEGER := 0;
    v_drawn     INTEGER := 0;
    v_judges    INTEGER := 0;
    v_category  TEXT;
    v_dob       DATE;
BEGIN
    IF v_advance NOT IN ('open', 'preparing', 'none') THEN
        RAISE EXCEPTION 'advance must be open, preparing or none, not %', v_advance;
    END IF;
    IF v_members NOT IN ('min', 'varied') THEN
        RAISE EXCEPTION 'members must be min or varied, not %', v_members;
    END IF;
    IF v_count < 1 THEN
        RAISE EXCEPTION 'entries must be at least 1';
    END IF;

    SELECT * INTO ev FROM events WHERE id = v_event_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'No event with id %', v_event_id;
    END IF;
    IF ev.status = 'draft' THEN
        RAISE EXCEPTION 'Event % (%) is a draft. Open its registration from the Events page first; this script won''t take it out of draft.', v_event_id, ev.title;
    END IF;
    IF ev.status = 'finalized' THEN
        RAISE EXCEPTION 'Event % (%) is finalized and can''t take entries.', v_event_id, ev.title;
    END IF;

    -- Accepted schools with students, and how many more entries each can
    -- have in this event.
    CREATE TEMP TABLE fill_schools ON COMMIT DROP AS
    SELECT sc.id, sc.name,
           GREATEST(ev.max_entries_per_school
                    - (SELECT COUNT(*) FROM entries t WHERE t.event_id = v_event_id AND t.school_id = sc.id), 0) AS room,
           0 AS added
    FROM schools sc
    WHERE sc.status = 'accepted'
      AND EXISTS (SELECT 1 FROM students st WHERE st.school_id = sc.id);

    SELECT COALESCE(SUM(room), 0) INTO v_room FROM fill_schools;
    IF v_room < v_count THEN
        RAISE EXCEPTION 'The accepted schools with students can only take % more entries in event % (% per school), not %.',
            v_room, v_event_id, ev.max_entries_per_school, v_count;
    END IF;

    -- Numbering for new students carries on from earlier runs.
    SELECT COALESCE(MAX(NULLIF(regexp_replace(name, '^Test Student \d+-', ''), name)::INTEGER), 0)
    INTO v_next_no
    FROM students
    WHERE name ~ ('^Test Student ' || v_event_id || '-\d+$');

    -- Round-robin: each pass takes the school with the fewest entries added
    -- so far that still has room, lowest id first.
    FOR i IN 1..v_count LOOP
        SELECT id, name INTO v_school
        FROM fill_schools
        WHERE room > added
        ORDER BY added, id
        LIMIT 1;

        INSERT INTO entries (event_id, school_id) VALUES (v_event_id, v_school.id)
        RETURNING id INTO v_entry_id;

        v_need := CASE v_members
            WHEN 'varied' THEN ev.min_members + (i - 1) % (ev.max_members - ev.min_members + 1)
            ELSE ev.min_members END;
        -- the school's own students who fit, not yet in this event
        FOR v_student IN
            SELECT st.id
            FROM students st
            WHERE st.school_id = v_school.id
              AND (ev.category = 'COMMON' OR st.category = ev.category)
              AND (ev.age_group = 'BOTH' OR student_age_group(st.dob) = ev.age_group)
              AND NOT EXISTS (
                  SELECT 1 FROM entry_members tm JOIN entries t ON t.id = tm.entry_id
                  WHERE tm.student_id = st.id AND t.event_id = v_event_id
              )
            ORDER BY st.id
            LIMIT v_need
        LOOP
            INSERT INTO entry_members (entry_id, student_id) VALUES (v_entry_id, v_student);
            v_need := v_need - 1;
            v_reused := v_reused + 1;
        END LOOP;

        -- and new students for the rest
        WHILE v_need > 0 LOOP
            v_next_no := v_next_no + 1;
            v_category := CASE ev.category
                WHEN 'COMMON' THEN (ARRAY['HI', 'MC', 'PC'])[1 + v_next_no % 3]
                ELSE ev.category END;
            -- Junior: born after 2014-01-01. Senior: on or before it.
            v_dob := CASE
                WHEN ev.age_group = 'JR' OR (ev.age_group = 'BOTH' AND v_next_no % 2 = 0)
                    THEN DATE '2014-06-01' + (v_next_no * 37) % 1400
                ELSE DATE '2004-01-01' + (v_next_no * 37) % 3500
            END;
            INSERT INTO students (school_id, name, category, dob)
            VALUES (v_school.id, format('Test Student %s-%s', v_event_id, lpad(v_next_no::TEXT, 3, '0')), v_category, v_dob)
            RETURNING id INTO v_student;
            INSERT INTO entry_members (entry_id, student_id) VALUES (v_entry_id, v_student);
            v_need := v_need - 1;
            v_created := v_created + 1;
        END LOOP;

        UPDATE fill_schools SET added = added + 1 WHERE id = v_school.id;
        v_added := v_added + 1;
    END LOOP;

    -- Take the event towards judging.
    IF v_advance IN ('preparing', 'open') THEN
        IF ev.status = 'registration_open' THEN
            UPDATE events SET status = 'registration_closed' WHERE id = v_event_id;
            ev.status := 'registration_closed';
        END IF;
        IF ev.status = 'registration_closed' THEN
            UPDATE events SET status = 'preparing' WHERE id = v_event_id;
            ev.status := 'preparing';
            -- the backend draws on this step; do the same
            v_drawn := assign_event_chest_numbers(v_event_id);
        END IF;
        -- entries added after the draw got their numbers as they went in

        INSERT INTO event_judges (event_id, user_id)
        SELECT v_event_id, u.id
        FROM users u
        WHERE u.role = 'judge' AND u.deleted_at IS NULL
        ON CONFLICT (event_id, user_id) DO NOTHING;
        GET DIAGNOSTICS v_judges = ROW_COUNT;
    END IF;

    IF v_advance = 'open' AND ev.status IN ('preparing', 'closed') THEN
        IF ev.scoring_mode = 'marks' AND NOT EXISTS (SELECT 1 FROM event_criteria WHERE event_id = v_event_id) THEN
            RAISE NOTICE 'Event % is scored by marks and has no criteria, so it stays in %. Add criteria, then open it from the app.', v_event_id, ev.status;
        ELSE
            UPDATE events SET status = 'open' WHERE id = v_event_id;
            ev.status := 'open';
        END IF;
    END IF;

    RAISE NOTICE 'Event % (% %/%, scored by %): added % entries, % existing students used, % test students created, % chest numbers drawn, % judges assigned. Status now %.',
        v_event_id, ev.title, ev.category, ev.age_group, ev.scoring_mode,
        v_added, v_reused, v_created, v_drawn, v_judges, ev.status;
END $$;

-- What the event looks like now.
SELECT sc.name AS school,
       COUNT(t.id) AS entries,
       MIN(t.chest_number) AS lowest_chest,
       MAX(t.chest_number) AS highest_chest
FROM entries t
JOIN schools sc ON sc.id = t.school_id
WHERE t.event_id = :'event_id'
GROUP BY sc.name
ORDER BY sc.name;

COMMIT;

-- Test data — remove the entries of one event, and the test students
-- test_fill_event_entries.sql created for it
--
-- FOR TEST DATABASES ONLY. Never run this against the live database.
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v event_id=55 -f test_clear_event_entries.sql
--
-- Deletes EVERY entry of the event (with its members, scores and positions),
-- not just the ones the fill script added. It then deletes the students named
-- "Test Student <event>-<n>" that are no longer in any entry. Existing
-- students the fill script reused are left alone.
--
-- The event keeps its status and its judges: no status leads back. A
-- finalized event is refused, since its results are locked.

\if :{?event_id}
\else
    \echo 'Say which event: -v event_id=<id>'
    \quit
\endif

BEGIN;

SELECT set_config('clear.event_id', :'event_id', true) \gset ignored_

DO $$
DECLARE
    v_event_id BIGINT := current_setting('clear.event_id')::BIGINT;
    v_status   TEXT;
    v_entries  INTEGER;
    v_students INTEGER;
BEGIN
    SELECT status INTO v_status FROM events WHERE id = v_event_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'No event with id %', v_event_id;
    END IF;
    IF v_status = 'finalized' THEN
        RAISE EXCEPTION 'Event % is finalized; its entries back its results and can''t be deleted.', v_event_id;
    END IF;

    DELETE FROM entries WHERE event_id = v_event_id;
    GET DIAGNOSTICS v_entries = ROW_COUNT;

    DELETE FROM students st
    WHERE st.name ~ ('^Test Student ' || v_event_id || '-\d+$')
      AND NOT EXISTS (SELECT 1 FROM entry_members tm WHERE tm.student_id = st.id);
    GET DIAGNOSTICS v_students = ROW_COUNT;

    RAISE NOTICE 'Event %: deleted % entries and % test students. Status stays %.', v_event_id, v_entries, v_students, v_status;
END $$;

COMMIT;

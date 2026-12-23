-- Deletes EVERY event and everything hanging off it, whatever its status.
--
-- Removed along with the events (ON DELETE CASCADE): judges assigned to events,
-- criteria, entries, entry members, scores, placements, standings and results.
-- Schools, students, users and app_settings are left alone.
--
-- The status/lock triggers would refuse most of this (events outside
-- draft/preparing, anything finalized, results at all), so their user triggers
-- are switched off for the duration. DISABLE TRIGGER USER leaves the internal
-- foreign-key triggers running, which is what makes the cascade happen.
--
-- Everything runs in one transaction. ALTER TABLE is transactional in Postgres,
-- so other sessions never see the triggers disabled, and if anything fails the
-- whole thing rolls back with the triggers still on. The ALTERs take an ACCESS
-- EXCLUSIVE lock on each table, so the app will block briefly while it runs.
--
-- Irreversible. Take a backup first.
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f delete_all_events.sql

BEGIN;

ALTER TABLE events          DISABLE TRIGGER USER;
ALTER TABLE event_judges    DISABLE TRIGGER USER;
ALTER TABLE event_criteria  DISABLE TRIGGER USER;
ALTER TABLE entries         DISABLE TRIGGER USER;
ALTER TABLE entry_members   DISABLE TRIGGER USER;
ALTER TABLE scores          DISABLE TRIGGER USER;
ALTER TABLE entry_placements DISABLE TRIGGER USER;
ALTER TABLE event_standings DISABLE TRIGGER USER;
ALTER TABLE results         DISABLE TRIGGER USER;

DO $$
DECLARE
    n BIGINT;
BEGIN
    DELETE FROM events;
    GET DIAGNOSTICS n = ROW_COUNT;
    RAISE NOTICE 'Deleted % event(s)', n;
END;
$$;

ALTER TABLE events          ENABLE TRIGGER USER;
ALTER TABLE event_judges    ENABLE TRIGGER USER;
ALTER TABLE event_criteria  ENABLE TRIGGER USER;
ALTER TABLE entries         ENABLE TRIGGER USER;
ALTER TABLE entry_members   ENABLE TRIGGER USER;
ALTER TABLE scores          ENABLE TRIGGER USER;
ALTER TABLE entry_placements ENABLE TRIGGER USER;
ALTER TABLE event_standings ENABLE TRIGGER USER;
ALTER TABLE results         ENABLE TRIGGER USER;

COMMIT;

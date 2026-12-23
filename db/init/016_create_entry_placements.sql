-- Positions given directly by the judges, for events with
-- scoring_mode = 'positions'. One shared sheet per event: any judge of the
-- event (or an admin) sets, moves or clears an entry's position, and the
-- last write wins. recorded_by is who made the last change.
--
-- One row per entry (an entry holds at most one position). Several entries
-- may share a position: there is deliberately no unique on
-- (event_id, position). The position must be one listed in the event's
-- event_standings, and each entry on it gets that position's full points
-- at finalize.
--
--   validate_placement                 INSERT / UPDATE   P0701-P0704
--   protect_finalized_placement_delete DELETE            P0705

CREATE TABLE IF NOT EXISTS entry_placements (
    id BIGSERIAL PRIMARY KEY,
    event_id BIGINT NOT NULL,
    entry_id BIGINT NOT NULL,
    position INTEGER NOT NULL CHECK (position >= 1),
    recorded_by BIGINT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT uq_entry_placement_entry
        UNIQUE (entry_id),

    CONSTRAINT fk_event
        FOREIGN KEY (event_id)
        REFERENCES events(id)
        ON DELETE CASCADE,

    CONSTRAINT fk_entry
        FOREIGN KEY (entry_id)
        REFERENCES entries(id)
        ON DELETE CASCADE,

    CONSTRAINT fk_recorded_by
        FOREIGN KEY (recorded_by)
        REFERENCES users(id)
        ON DELETE SET NULL
);

CREATE INDEX IF NOT EXISTS idx_entry_placements_event ON entry_placements(event_id);


CREATE OR REPLACE FUNCTION validate_placement()
RETURNS TRIGGER AS $$
DECLARE
    ev_status  TEXT;
    ev_mode    TEXT;
BEGIN
    -- Only recorded_by / updated_at changed (for example ON DELETE SET NULL
    -- from a user): bookkeeping, not a new position.
    IF TG_OP = 'UPDATE'
       AND NEW.event_id = OLD.event_id
       AND NEW.entry_id = OLD.entry_id
       AND NEW.position = OLD.position THEN
        RETURN NEW;
    END IF;

    -- FOR SHARE: a write racing a concurrent finalize waits for it and then
    -- sees 'finalized' (see 013_lock_finalized_events.sql).
    SELECT status, scoring_mode INTO ev_status, ev_mode
    FROM events WHERE id = NEW.event_id
    FOR SHARE;

    IF ev_status IS DISTINCT FROM 'open' THEN
        RAISE EXCEPTION
        USING ERRCODE = 'P0701',
        MESSAGE = FORMAT('Positions can only be entered while the event is OPEN. Current status: %s', ev_status);
    END IF;

    IF ev_mode IS DISTINCT FROM 'positions' THEN
        RAISE EXCEPTION
        USING ERRCODE = 'P0702',
        MESSAGE = 'This event is scored by marks, not by positions';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM entries WHERE id = NEW.entry_id AND event_id = NEW.event_id) THEN
        RAISE EXCEPTION
        USING ERRCODE = 'P0703',
        MESSAGE = FORMAT('Entry %s does not belong to event %s', NEW.entry_id, NEW.event_id);
    END IF;

    IF NOT EXISTS (SELECT 1 FROM event_standings WHERE event_id = NEW.event_id AND position = NEW.position) THEN
        RAISE EXCEPTION
        USING ERRCODE = 'P0704',
        MESSAGE = FORMAT('Position %s is not in this event''s points list', NEW.position);
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_validate_placement ON entry_placements;
CREATE TRIGGER trg_validate_placement
BEFORE INSERT OR UPDATE ON entry_placements
FOR EACH ROW
EXECUTE FUNCTION validate_placement();


-- Placements back a finalized event's results, so they are locked with it.
-- Writes outside 'open' are already refused above.
CREATE OR REPLACE FUNCTION protect_finalized_placement_delete()
RETURNS TRIGGER AS $$
DECLARE
    ev_status TEXT;
BEGIN
    -- In a cascade from the event itself the row is already gone and this
    -- finds nothing; that delete is vetted by the events triggers.
    SELECT status INTO ev_status FROM events WHERE id = OLD.event_id FOR SHARE;

    IF ev_status = 'finalized' THEN
        RAISE EXCEPTION
        USING ERRCODE = 'P0705',
        MESSAGE = 'Positions of a finalized event cannot be removed';
    END IF;

    RETURN OLD;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_protect_finalized_placement_delete ON entry_placements;
CREATE TRIGGER trg_protect_finalized_placement_delete
BEFORE DELETE ON entry_placements
FOR EACH ROW
EXECUTE FUNCTION protect_finalized_placement_delete();

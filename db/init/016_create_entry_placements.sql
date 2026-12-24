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
-- A NULL position is a consolation prize (events.consolation_enabled). An
-- event has at most
--   5 - GREATEST(entries holding a position, positions in the points list)
-- of them, so they bring the winners up to 5. Positions themselves are never
-- limited. The same rule is in the backend (core.ConsolationSlots) and the
-- frontend (lib/consolation.ts).
--
--   validate_placement                 INSERT / UPDATE   P0701-P0704, P0706-P0708
--   protect_finalized_placement_delete DELETE            P0705

CREATE TABLE IF NOT EXISTS entry_placements (
    id BIGSERIAL PRIMARY KEY,
    event_id BIGINT NOT NULL,
    entry_id BIGINT NOT NULL,
    position INTEGER CHECK (position >= 1),  -- NULL = consolation prize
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
    ev_consolation BOOLEAN;
    n_listed       INTEGER;
    n_placed       INTEGER;
    n_consolation  INTEGER;
BEGIN
    -- Only recorded_by / updated_at changed (for example ON DELETE SET NULL
    -- from a user): bookkeeping, not a new position.
    IF TG_OP = 'UPDATE'
       AND NEW.event_id = OLD.event_id
       AND NEW.entry_id = OLD.entry_id
       AND NEW.position IS NOT DISTINCT FROM OLD.position THEN
        RETURN NEW;
    END IF;

    -- The lock makes a write racing a concurrent finalize wait for it and then
    -- see 'finalized' (see 013_lock_finalized_events.sql). NO KEY UPDATE rather
    -- than SHARE, so two judges writing at once also wait for each other and
    -- can't both take the last consolation prize.
    SELECT status, scoring_mode, consolation_enabled INTO ev_status, ev_mode, ev_consolation
    FROM events WHERE id = NEW.event_id
    FOR NO KEY UPDATE;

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

    IF NEW.position IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM event_standings WHERE event_id = NEW.event_id AND position = NEW.position) THEN
        RAISE EXCEPTION
        USING ERRCODE = 'P0704',
        MESSAGE = FORMAT('Position %s is not in this event''s points list', NEW.position);
    END IF;

    IF NEW.position IS NULL AND NOT ev_consolation THEN
        RAISE EXCEPTION
        USING ERRCODE = 'P0706',
        MESSAGE = 'This event has no consolation prizes';
    END IF;

    -- The sheet as it will be after this write. The entry's own current row is
    -- left out, since this write replaces it.
    SELECT COUNT(*) INTO n_listed FROM event_standings WHERE event_id = NEW.event_id;
    SELECT COUNT(position), COUNT(*) - COUNT(position) INTO n_placed, n_consolation
    FROM entry_placements
    WHERE event_id = NEW.event_id AND entry_id <> NEW.entry_id;

    IF NEW.position IS NULL THEN
        n_consolation := n_consolation + 1;
    ELSE
        n_placed := n_placed + 1;
    END IF;

    IF n_consolation > 0 AND n_consolation > 5 - GREATEST(n_placed, n_listed) THEN
        IF NEW.position IS NULL THEN
            RAISE EXCEPTION
            USING ERRCODE = 'P0707',
            MESSAGE = 'No consolation prize is left for this event';
        END IF;
        RAISE EXCEPTION
        USING ERRCODE = 'P0708',
        MESSAGE = 'The event already has 5 winners; a consolation prize must be removed first';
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

CREATE TABLE events (
    id BIGSERIAL PRIMARY KEY,
    title TEXT NOT NULL,
    description TEXT DEFAULT '',
    min_members INTEGER NOT NULL,
    max_members INTEGER NOT NULL,
    max_entries_per_school INTEGER NOT NULL,
    status TEXT NOT NULL
        CHECK (status IN (
            'draft',
            'registration_open',
            'registration_closed',
            'preparing',
            'open',
            'closed',
            'finalized'
        )),
    -- COMMON events are open to students of every category.
    category TEXT NOT NULL
        CHECK (category IN ('HI', 'MC', 'PC', 'COMMON')),
    -- JR / SR events only take students of that age group (see
    -- student_age_group in 008_create_entry_members.sql); BOTH takes any age.
    age_group TEXT NOT NULL DEFAULT 'BOTH'
        CHECK (age_group IN ('JR', 'SR', 'BOTH')),
    -- How many criteria, in event_criteria.sort_order, break a tie on total
    -- score when results are computed. 0 = off: tied entries share the
    -- position. Not a core field: editable until the event is finalized.
    tiebreak_criteria_count INTEGER NOT NULL DEFAULT 1
        CHECK (tiebreak_criteria_count >= 0),
    -- How results are worked out. 'marks': judges score every entry on every
    -- criterion and entries are ranked by total. 'positions': judges enter
    -- the final positions directly (entry_placements). Editable only in
    -- draft or preparing, so it is fixed before judging can start.
    scoring_mode TEXT NOT NULL DEFAULT 'marks'
        CHECK (scoring_mode IN ('marks', 'positions')),
    -- Give consolation prizes, bringing the event's winners up to 5 (see
    -- validate_placement in 016_create_entry_placements.sql for the rule).
    -- Not a core field: editable until the event is finalized.
    consolation_enabled BOOLEAN NOT NULL DEFAULT FALSE,
    -- Events scored by marks: how far behind the lowest place held an entry's
    -- total may be and still get a consolation prize, as a percentage of the
    -- event's total marks (the sum of event_criteria.max_score). Applied by
    -- the backend at finalize; editable until then.
    consolation_gap_percent NUMERIC(5,2) NOT NULL DEFAULT 5
        CHECK (consolation_gap_percent BETWEEN 0 AND 100),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_member_range
        CHECK (min_members <= max_members)
);

-- Lifecycle:
--   draft -> registration_open <-> registration_closed -> preparing
--         -> open <-> closed -> finalized
--
-- Chest numbers are drawn in one batch on registration_closed -> preparing
-- (see assign_event_chest_numbers in 007_create_entries.sql), so the entry
-- list is stable by the time numbers exist.
CREATE OR REPLACE FUNCTION protect_event_after_draft_or_finalized()
RETURNS TRIGGER AS $$
BEGIN
    IF OLD.status = 'finalized' THEN
        RAISE EXCEPTION
        USING ERRCODE = 'P0201',
        MESSAGE = 'Event is "finalized" and cannot be modified';
    END IF;

    -- Enforce the lifecycle graph. This also subsumes the old "cannot go back
    -- to draft" rule: no edge leads into draft.
    IF NEW.status IS DISTINCT FROM OLD.status THEN
        IF NOT (
            (OLD.status = 'draft'               AND NEW.status = 'registration_open')                  OR
            (OLD.status = 'registration_open'   AND NEW.status = 'registration_closed')                OR
            (OLD.status = 'registration_closed' AND NEW.status IN ('registration_open', 'preparing'))  OR
            (OLD.status = 'preparing'           AND NEW.status = 'open')                               OR
            (OLD.status = 'open'                AND NEW.status = 'closed')                             OR
            (OLD.status = 'closed'              AND NEW.status IN ('open', 'finalized'))
        ) THEN
            RAISE EXCEPTION
            USING ERRCODE = 'P0202',
            MESSAGE = FORMAT('Invalid event status transition: %s -> %s', OLD.status, NEW.status);
        END IF;
    END IF;

    -- If already left draft previously, core fields are frozen
    IF OLD.status <> 'draft' THEN
        IF NEW.title        <> OLD.title OR
           NEW.category     <> OLD.category OR
           NEW.age_group    <> OLD.age_group OR
           NEW.description  <> OLD.description OR
           NEW.max_entries_per_school    <> OLD.max_entries_per_school OR
           NEW.min_members <> OLD.min_members OR
           NEW.max_members <> OLD.max_members THEN

            RAISE EXCEPTION
            USING ERRCODE = 'P0203',
            MESSAGE = 'Event core fields cannot be edited after leaving "draft"';
        END IF;

    END IF;

    -- The scoring mode decides what judges enter, so it is fixed once
    -- judging can start.
    IF NEW.scoring_mode IS DISTINCT FROM OLD.scoring_mode
       AND OLD.status NOT IN ('draft', 'preparing') THEN
        RAISE EXCEPTION
        USING ERRCODE = 'P0219',
        MESSAGE = FORMAT('Scoring mode can only be changed while the event is DRAFT or PREPARING. Current status: %s', OLD.status);
    END IF;

    -- Turning consolation prizes off would strand the ones already on the
    -- positions sheet.
    IF OLD.consolation_enabled AND NOT NEW.consolation_enabled
       AND EXISTS (SELECT 1 FROM entry_placements WHERE event_id = OLD.id AND position IS NULL) THEN
        RAISE EXCEPTION
        USING ERRCODE = 'P0220',
        MESSAGE = 'Consolation prizes cannot be turned off while entries hold one';
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER protect_event_after_draft_or_finalized
BEFORE UPDATE ON events
FOR EACH ROW
EXECUTE FUNCTION protect_event_after_draft_or_finalized();

CREATE OR REPLACE FUNCTION protect_finalized_event_delete()
RETURNS TRIGGER AS $$
BEGIN
    IF OLD.status = 'finalized' THEN
        RAISE EXCEPTION USING ERRCODE = 'P0216',
        MESSAGE = 'Event is "finalized" and cannot be deleted';
    END IF;
    RETURN OLD;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER protect_finalized_event_delete
BEFORE DELETE ON events
FOR EACH ROW
EXECUTE FUNCTION protect_finalized_event_delete();

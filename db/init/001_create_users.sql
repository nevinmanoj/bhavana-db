CREATE TABLE users (
    id BIGSERIAL PRIMARY KEY,
    name TEXT NOT NULL,
    email TEXT NOT NULL,
    password_hash TEXT NOT NULL,
    role TEXT NOT NULL
        CHECK (role IN ('admin', 'judge','school_admin')),
        -- TODO , host(manage events and entries)
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    -- soft delete: NULL = active. The row is kept so scores keep their judge.
    deleted_at TIMESTAMPTZ,

    CONSTRAINT email_normalized CHECK (email = lower(btrim(email)))
);

-- unique among active accounts only, so a deleted user's email can be reused
CREATE UNIQUE INDEX users_email_active_key ON users (email) WHERE deleted_at IS NULL;

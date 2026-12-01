-- ============================================================================
-- 007_user_access.sql — Additive citizen access control & audit log
-- Safe & idempotent: run manually in pgAdmin on Neon.
-- ============================================================================

BEGIN;

ALTER TABLE citizensense_users_tbl
    ADD COLUMN IF NOT EXISTS is_active BOOLEAN NOT NULL DEFAULT TRUE;

-- Sync initial is_active from existing active flag so no existing user is locked out
UPDATE citizensense_users_tbl
SET is_active = COALESCE(active, TRUE)
WHERE is_active IS DISTINCT FROM COALESCE(active, TRUE);

CREATE TABLE IF NOT EXISTS citizensense_user_access_logs_tbl (
    id              SERIAL PRIMARY KEY,
    target_user_id  INTEGER NOT NULL REFERENCES citizensense_users_tbl(id) ON DELETE CASCADE,
    changed_by_id   INTEGER NOT NULL REFERENCES citizensense_users_tbl(id) ON DELETE CASCADE,
    action          VARCHAR(20) NOT NULL CHECK (action IN ('grant', 'revoke')),
    reason          TEXT,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_user_access_logs_target
    ON citizensense_user_access_logs_tbl (target_user_id, created_at DESC);

COMMIT;

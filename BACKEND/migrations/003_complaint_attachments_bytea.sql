-- ============================================================================
-- Migration 003: Store complaint attachments (images/PDF) in PostgreSQL BYTEA
-- Safe, idempotent, additive-only migration for PostgreSQL (Neon & Localhost).
-- Prevents attachment loss across Render free-tier redeploys/restarts.
-- ============================================================================

BEGIN;

CREATE TABLE IF NOT EXISTS complaint_attachments_tbl (
    id              INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    complaint_id    INTEGER        NOT NULL UNIQUE,
    filename        VARCHAR(255)   NOT NULL,
    content_type    VARCHAR(100)   NOT NULL,
    data            BYTEA          NOT NULL,
    size_bytes      INTEGER        NOT NULL,
    created_at      TIMESTAMPTZ    NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_complaint_attachments_complaint_id
    ON complaint_attachments_tbl (complaint_id);

COMMIT;

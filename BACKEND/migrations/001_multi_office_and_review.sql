-- ============================================================================
-- Migration 001: Multi-Office Routing, Flagged Review & Feedback Loop
-- Safe, idempotent, additive-only migration for PostgreSQL (Aiven & Localhost).
-- Keeps all existing columns and data intact.
-- ============================================================================

BEGIN;

-- 1. New columns on complaints_tbl
ALTER TABLE complaints_tbl
    ADD COLUMN IF NOT EXISTS flagged BOOLEAN NOT NULL DEFAULT FALSE;

ALTER TABLE complaints_tbl
    ADD COLUMN IF NOT EXISTS flag_reason TEXT;

ALTER TABLE complaints_tbl
    ADD COLUMN IF NOT EXISTS needs_review BOOLEAN NOT NULL DEFAULT FALSE;

-- 2. Junction table for multi-office routing
CREATE TABLE IF NOT EXISTS complaint_offices_tbl (
    id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    complaint_id INTEGER NOT NULL,
    office_id INTEGER NOT NULL,
    status VARCHAR(30) NOT NULL DEFAULT 'pending',
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_complaint_offices_pair UNIQUE (complaint_id, office_id)
);

CREATE INDEX IF NOT EXISTS ix_complaint_offices_complaint_id
    ON complaint_offices_tbl (complaint_id);

CREATE INDEX IF NOT EXISTS ix_complaint_offices_office_id
    ON complaint_offices_tbl (office_id);

-- 3. Per-office responses table
CREATE TABLE IF NOT EXISTS complaint_responses_tbl (
    id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    complaint_id INTEGER NOT NULL,
    office_id INTEGER NOT NULL,
    staff_id INTEGER,
    message TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_complaint_responses_complaint_id
    ON complaint_responses_tbl (complaint_id);

CREATE INDEX IF NOT EXISTS ix_complaint_responses_office_id
    ON complaint_responses_tbl (office_id);

-- 4. Supervised feedback-loop corrections table
CREATE TABLE IF NOT EXISTS classification_corrections_tbl (
    id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    complaint_id INTEGER NOT NULL,
    corrected_by_id INTEGER NOT NULL,
    old_category_id INTEGER,
    new_category_id INTEGER,
    old_office_id INTEGER,
    new_office_id INTEGER,
    description TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_classification_corrections_complaint_id
    ON classification_corrections_tbl (complaint_id);

-- 5. Backfill complaint_offices_tbl from existing office_id
INSERT INTO complaint_offices_tbl (complaint_id, office_id, status)
SELECT
    c.complaint_id,
    c.office_id,
    CASE
        WHEN c.status IN ('resolved', 'closed') THEN 'resolved'
        WHEN c.status = 'in_progress' THEN 'in_progress'
        ELSE 'pending'
    END
FROM complaints_tbl c
WHERE c.office_id IS NOT NULL
ON CONFLICT (complaint_id, office_id) DO NOTHING;

-- 6. Backfill complaint_offices_tbl from existing comma-separated co_office_ids
INSERT INTO complaint_offices_tbl (complaint_id, office_id, status)
SELECT
    c.complaint_id,
    CAST(TRIM(x.oid_str) AS INTEGER) AS office_id,
    CASE
        WHEN c.status IN ('resolved', 'closed') THEN 'resolved'
        WHEN c.status = 'in_progress' THEN 'in_progress'
        ELSE 'pending'
    END
FROM complaints_tbl c
CROSS JOIN LATERAL regexp_split_to_table(COALESCE(c.co_office_ids, ''), ',') AS x(oid_str)
WHERE TRIM(x.oid_str) ~ '^\d+$'
ON CONFLICT (complaint_id, office_id) DO NOTHING;

-- 7. Backfill complaint_responses_tbl from existing response_message (idempotent)
INSERT INTO complaint_responses_tbl (complaint_id, office_id, staff_id, message, created_at)
SELECT
    c.complaint_id,
    COALESCE(c.office_id, 1),
    NULL,
    c.response_message,
    COALESCE(c.date_resolved, c.date_submitted, NOW())
FROM complaints_tbl c
WHERE c.response_message IS NOT NULL
  AND TRIM(c.response_message) <> ''
  AND NOT EXISTS (
      SELECT 1
      FROM complaint_responses_tbl r
      WHERE r.complaint_id = c.complaint_id
        AND r.office_id = COALESCE(c.office_id, 1)
        AND r.message = c.response_message
  );

COMMIT;

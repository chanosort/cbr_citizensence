-- ============================================================================
-- CitizenSense — Full 15-Table Schema with Foreign Keys (PostgreSQL)
-- All table names end with _tbl, matching the production database.
-- Run once on a fresh local database:
--   psql -U postgres -d citizensense_local -f 000_full_schema_localhost.sql
-- ============================================================================

BEGIN;

-- Lookup tables used by app office_id and location_id values.
CREATE TABLE IF NOT EXISTS citizensense_offices_tbl (
    id       INTEGER PRIMARY KEY,
    name     VARCHAR(160) NOT NULL UNIQUE,
    active   BOOLEAN NOT NULL DEFAULT TRUE
);

INSERT INTO citizensense_offices_tbl (id, name, active) VALUES
    (1, 'City Engineering Office', TRUE),
    (2, 'City Health Office', TRUE),
    (3, 'City Environment & Natural Resources Office (CENRO)', TRUE),
    (4, 'City Social Welfare & Development Office (CSWDO)', TRUE),
    (5, 'City Disaster Risk Reduction & Management Office (CDRRMO)', TRUE),
    (6, 'City Public Safety Office (PSO)', TRUE),
    (7, 'City Mayor''s Office', TRUE)
ON CONFLICT (id) DO NOTHING;

-- Lookup tables from the original design. The application stores these IDs
-- on complaint rows, so each ID must point to a real lookup row.
CREATE TABLE IF NOT EXISTS categories_tbl (
    category_id   INTEGER PRIMARY KEY,
    category_name VARCHAR(100) NOT NULL UNIQUE,
    description   TEXT,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO categories_tbl (category_id, category_name) VALUES
    (1, 'Road & Infrastructure'),
    (2, 'Streetlights & Electricity'),
    (3, 'Drainage & Flooding'),
    (4, 'Garbage & Sanitation'),
    (5, 'Health Concerns'),
    (6, 'Peace, Order & Public Safety'),
    (7, 'Traffic & Transport'),
    (8, 'Social Welfare & Assistance'),
    (9, 'Noise & Public Nuisance'),
    (10, 'Other Concerns'),
    (17, 'Other (Legacy Dataset)')
ON CONFLICT (category_id) DO NOTHING;

CREATE TABLE IF NOT EXISTS complaint_statuses_tbl (
    status_id   INTEGER PRIMARY KEY,
    status_name VARCHAR(50) NOT NULL UNIQUE,
    description TEXT
);

INSERT INTO complaint_statuses_tbl (status_id, status_name) VALUES
    (1, 'Submitted'), (2, 'In Progress'), (3, 'Resolved'), (4, 'Closed')
ON CONFLICT (status_id) DO NOTHING;

CREATE TABLE IF NOT EXISTS risk_levels_tbl (
    risk_level_id INTEGER PRIMARY KEY,
    risk_name     VARCHAR(50) NOT NULL UNIQUE,
    description   TEXT
);

INSERT INTO risk_levels_tbl (risk_level_id, risk_name) VALUES
    (1, 'Low'), (2, 'Medium'), (3, 'High'), (4, 'Critical')
ON CONFLICT (risk_level_id) DO NOTHING;

CREATE TABLE IF NOT EXISTS citizensense_barangays_tbl (
    id   INTEGER PRIMARY KEY,
    name VARCHAR(100) NOT NULL UNIQUE
);

INSERT INTO citizensense_barangays_tbl (id, name) VALUES
    (1, 'Antonio Luna'), (2, 'Bay-ang'), (3, 'Bayabas'), (4, 'Caasinan'),
    (5, 'Cabinet'), (6, 'Calamba'), (7, 'Calibunan'), (8, 'Comagascas'),
    (9, 'Concepcion'), (10, 'Del Pilar'), (11, 'Katugasan'), (12, 'Kauswagan'),
    (13, 'La Union'), (14, 'Mabini'), (15, 'Mahaba'), (16, 'Poblacion 1'),
    (17, 'Poblacion 2'), (18, 'Poblacion 3'), (19, 'Poblacion 4'),
    (20, 'Poblacion 5'), (21, 'Poblacion 6'), (22, 'Poblacion 7'),
    (23, 'Poblacion 8'), (24, 'Poblacion 9'), (25, 'Poblacion 10'),
    (26, 'Poblacion 11'), (27, 'Poblacion 12'), (28, 'Puting Bato'),
    (29, 'Sanghan'), (30, 'Soriano'), (31, 'Tolosa')
ON CONFLICT (id) DO NOTHING;

-- ─────────────────────────────────────────────────────────────────────────────
-- TABLE 1: citizensense_users_tbl
-- App users: citizens, staff, admins.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS citizensense_users_tbl (
    id                      SERIAL PRIMARY KEY,
    name                    VARCHAR(160)   NOT NULL,
    username                VARCHAR(50)    UNIQUE,
    email                   VARCHAR(254)   NOT NULL UNIQUE,
    password_hash           VARCHAR(256)   NOT NULL,
    role                    VARCHAR(20)    NOT NULL DEFAULT 'citizen',
    office_id               INTEGER,
    active                  BOOLEAN        NOT NULL DEFAULT TRUE,
    is_active               BOOLEAN        NOT NULL DEFAULT TRUE,
    email_verified          BOOLEAN        NOT NULL DEFAULT FALSE,
    avatar_url              VARCHAR(255),
    failed_login_attempts   INTEGER        NOT NULL DEFAULT 0,
    locked_until            TIMESTAMPTZ,
    last_active_at          TIMESTAMPTZ,
    created_at              TIMESTAMPTZ    NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_citizensense_users_tbl_username  ON citizensense_users_tbl (username);
CREATE INDEX IF NOT EXISTS ix_citizensense_users_tbl_email     ON citizensense_users_tbl (email);

-- ─────────────────────────────────────────────────────────────────────────────
-- TABLE 2: complaints_tbl
-- Core complaint records filed by citizens.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS complaints_tbl (
    complaint_id            SERIAL PRIMARY KEY,
    user_id                 INTEGER        NOT NULL,            -- FK → citizensense_users_tbl.id
    office_id               INTEGER,                            -- primary office (nullable for flagged)
    category_id             INTEGER        DEFAULT 1,
    location_id             INTEGER        DEFAULT 1,
    location_details        VARCHAR(250),
    purok                   VARCHAR(100),
    landmark                VARCHAR(250),
    risk_level_id           INTEGER        DEFAULT 2,
    status_id               INTEGER        DEFAULT 1,
    title                   VARCHAR(200)   NOT NULL,
    description             TEXT           NOT NULL,
    attachment              VARCHAR(255),
    date_resolved           TIMESTAMP,
    status                  VARCHAR(30)    DEFAULT 'submitted',
    priority                VARCHAR(20)    DEFAULT 'medium',
    sentiment               VARCHAR(20)    DEFAULT 'neutral',
    confidence              FLOAT          DEFAULT 0.0,
    response_message        TEXT,
    co_office_ids           VARCHAR(100)   DEFAULT '',
    rating                  INTEGER,
    feedback_comment        TEXT,
    feedback_at             TIMESTAMPTZ,
    flagged                 BOOLEAN        NOT NULL DEFAULT FALSE,
    flag_reason             TEXT,
    needs_review            BOOLEAN        NOT NULL DEFAULT FALSE,
    date_submitted          TIMESTAMP      NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_complaints_tbl_user_id        ON complaints_tbl (user_id);
CREATE INDEX IF NOT EXISTS ix_complaints_tbl_date_submitted ON complaints_tbl (date_submitted);

-- ─────────────────────────────────────────────────────────────────────────────
-- TABLE 3: citizensense_otp_tokens_tbl
-- One-time passwords for email verification and password reset.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS citizensense_otp_tokens_tbl (
    id          SERIAL PRIMARY KEY,
    email       VARCHAR(254)   NOT NULL,
    purpose     VARCHAR(30)    NOT NULL,     -- 'verify_email' | 'reset_password'
    code_hash   VARCHAR(128)   NOT NULL,
    expires_at  TIMESTAMPTZ    NOT NULL,
    used        BOOLEAN        NOT NULL DEFAULT FALSE,
    created_at  TIMESTAMPTZ    NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_citizensense_otp_tokens_tbl_email ON citizensense_otp_tokens_tbl (email);

-- ─────────────────────────────────────────────────────────────────────────────
-- TABLE 4: citizensense_notifications_tbl
-- In-app per-user notifications.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS citizensense_notifications_tbl (
    id              SERIAL PRIMARY KEY,
    user_id         INTEGER        NOT NULL,
    complaint_id    INTEGER,
    type            VARCHAR(30)    NOT NULL DEFAULT 'new_complaint',  -- 'new_complaint' | 'status_update'
    text            TEXT           NOT NULL,
    is_read         BOOLEAN        NOT NULL DEFAULT FALSE,
    created_at      TIMESTAMPTZ    NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_citizensense_notifications_tbl_user_id    ON citizensense_notifications_tbl (user_id);
CREATE INDEX IF NOT EXISTS ix_citizensense_notifications_tbl_created_at ON citizensense_notifications_tbl (created_at);

-- ─────────────────────────────────────────────────────────────────────────────
-- TABLE 5: citizensense_complaint_messages_tbl
-- Threaded messages between citizen and office on a complaint.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS citizensense_complaint_messages_tbl (
    id              SERIAL PRIMARY KEY,
    complaint_id    INTEGER        NOT NULL,
    sender_id       INTEGER        NOT NULL,
    sender_role     VARCHAR(20)    NOT NULL,
    sender_name     VARCHAR(160)   NOT NULL,
    message         TEXT           NOT NULL,
    created_at      TIMESTAMPTZ    NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_citizensense_complaint_messages_tbl_complaint_id ON citizensense_complaint_messages_tbl (complaint_id);
CREATE INDEX IF NOT EXISTS ix_citizensense_complaint_messages_tbl_created_at   ON citizensense_complaint_messages_tbl (created_at);

-- ─────────────────────────────────────────────────────────────────────────────
-- TABLE 6: citizensense_activity_logs_tbl
-- Audit trail for all admin/staff actions.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS citizensense_activity_logs_tbl (
    id          SERIAL PRIMARY KEY,
    actor_id    INTEGER,
    actor_name  VARCHAR(160)   NOT NULL,
    actor_role  VARCHAR(20)    NOT NULL,
    action      VARCHAR(60)    NOT NULL,
    summary     TEXT           NOT NULL,
    target_type VARCHAR(40),
    target_id   INTEGER,
    created_at  TIMESTAMPTZ    NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_citizensense_activity_logs_tbl_created_at ON citizensense_activity_logs_tbl (created_at);

-- ─────────────────────────────────────────────────────────────────────────────
-- TABLE 7: citizensense_announcements_tbl
-- Public announcements displayed in the app slideshow.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS citizensense_announcements_tbl (
    id                  SERIAL PRIMARY KEY,
    title               VARCHAR(200)   NOT NULL,
    content             TEXT           NOT NULL,
    category            VARCHAR(40)    NOT NULL DEFAULT 'Announcement',
    status              VARCHAR(20)    NOT NULL DEFAULT 'approved',  -- approved | pending | rejected
    is_active           BOOLEAN        NOT NULL DEFAULT TRUE,
    created_by_id       INTEGER        NOT NULL,
    created_by_name     VARCHAR(160)   NOT NULL,
    created_by_role     VARCHAR(20)    NOT NULL DEFAULT 'admin',
    reviewed_by_name    VARCHAR(160),
    created_at          TIMESTAMPTZ    NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_citizensense_announcements_tbl_created_by_id ON citizensense_announcements_tbl (created_by_id);
CREATE INDEX IF NOT EXISTS ix_citizensense_announcements_tbl_created_at    ON citizensense_announcements_tbl (created_at);

-- ─────────────────────────────────────────────────────────────────────────────
-- TABLE 8: citizensense_login_attempts_tbl
-- Rate-limiting log for login attempts per IP.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS citizensense_login_attempts_tbl (
    id          SERIAL PRIMARY KEY,
    ip_address  VARCHAR(64)    NOT NULL,
    account     VARCHAR(254),
    success     BOOLEAN        NOT NULL DEFAULT FALSE,
    created_at  TIMESTAMPTZ    NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_citizensense_login_attempts_tbl_ip_address ON citizensense_login_attempts_tbl (ip_address);
CREATE INDEX IF NOT EXISTS ix_citizensense_login_attempts_tbl_created_at ON citizensense_login_attempts_tbl (created_at);

-- ─────────────────────────────────────────────────────────────────────────────
-- TABLE 9: citizensense_security_questions_tbl
-- Security questions for account recovery.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS citizensense_security_questions_tbl (
    id          SERIAL PRIMARY KEY,
    user_id     INTEGER        NOT NULL,
    question    VARCHAR(512)   NOT NULL,
    answer_hash VARCHAR(256)   NOT NULL,
    position    INTEGER        NOT NULL DEFAULT 1
);

CREATE INDEX IF NOT EXISTS ix_citizensense_security_questions_tbl_user_id ON citizensense_security_questions_tbl (user_id);

-- ─────────────────────────────────────────────────────────────────────────────
-- TABLE 10: complaint_offices_tbl  (Step 3 — multi-office routing)
-- Junction table: which offices are assigned to a complaint and their status.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS complaint_offices_tbl (
    id              INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    complaint_id    INTEGER        NOT NULL,
    office_id       INTEGER        NOT NULL,
    status          VARCHAR(30)    NOT NULL DEFAULT 'pending',   -- pending | in_progress | resolved
    updated_at      TIMESTAMPTZ    NOT NULL DEFAULT NOW(),
    CONSTRAINT uq_complaint_offices_pair UNIQUE (complaint_id, office_id)
);

CREATE INDEX IF NOT EXISTS ix_complaint_offices_complaint_id ON complaint_offices_tbl (complaint_id);
CREATE INDEX IF NOT EXISTS ix_complaint_offices_office_id    ON complaint_offices_tbl (office_id);

-- ─────────────────────────────────────────────────────────────────────────────
-- TABLE 11: complaint_responses_tbl  (Step 3 — per-office responses)
-- Each office's individual response message on a complaint.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS complaint_responses_tbl (
    id              INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    complaint_id    INTEGER        NOT NULL,
    office_id       INTEGER        NOT NULL,
    staff_id        INTEGER,
    message         TEXT           NOT NULL,
    created_at      TIMESTAMPTZ    NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_complaint_responses_complaint_id ON complaint_responses_tbl (complaint_id);
CREATE INDEX IF NOT EXISTS ix_complaint_responses_office_id    ON complaint_responses_tbl (office_id);

-- ─────────────────────────────────────────────────────────────────────────────
-- TABLE 12: classification_corrections_tbl  (Step 3 — feedback loop)
-- Records admin/staff reclassifications used to retrain the AI classifier.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS classification_corrections_tbl (
    id                  INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    complaint_id        INTEGER        NOT NULL,
    corrected_by_id     INTEGER        NOT NULL,
    old_category_id     INTEGER,
    new_category_id     INTEGER,
    old_office_id       INTEGER,
    new_office_id       INTEGER,
    description         TEXT           NOT NULL,
    created_at          TIMESTAMPTZ    NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_classification_corrections_complaint_id ON classification_corrections_tbl (complaint_id);

-- ─────────────────────────────────────────────────────────────────────────────
-- TABLE 13: complaint_attachments_tbl  (Migration 003 — BYTEA attachment storage)
-- Stores uploaded complaint images/PDFs directly in PostgreSQL.
-- ─────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS complaint_attachments_tbl (
    id              INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    complaint_id    INTEGER        NOT NULL UNIQUE,
    filename        VARCHAR(255)   NOT NULL,
    content_type    VARCHAR(100)   NOT NULL,
    data            BYTEA          NOT NULL,
    size_bytes      INTEGER        NOT NULL,
    created_at      TIMESTAMPTZ    NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_complaint_attachments_complaint_id ON complaint_attachments_tbl (complaint_id);

-- Foreign keys are what make relationships visible in database ERD tools.
-- The columns above may contain IDs, but IDs alone do not create relationships.
-- Add constraints idempotently so this script also repairs an existing schema.
ALTER TABLE citizensense_complaint_messages_tbl ALTER COLUMN sender_id DROP NOT NULL;
ALTER TABLE citizensense_announcements_tbl ALTER COLUMN created_by_id DROP NOT NULL;
ALTER TABLE classification_corrections_tbl ALTER COLUMN corrected_by_id DROP NOT NULL;

DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_complaints_category' AND conrelid = 'complaints_tbl'::regclass) THEN
        ALTER TABLE complaints_tbl ADD CONSTRAINT fk_complaints_category FOREIGN KEY (category_id) REFERENCES categories_tbl(category_id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_complaints_risk_level' AND conrelid = 'complaints_tbl'::regclass) THEN
        ALTER TABLE complaints_tbl ADD CONSTRAINT fk_complaints_risk_level FOREIGN KEY (risk_level_id) REFERENCES risk_levels_tbl(risk_level_id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_complaints_status' AND conrelid = 'complaints_tbl'::regclass) THEN
        ALTER TABLE complaints_tbl ADD CONSTRAINT fk_complaints_status FOREIGN KEY (status_id) REFERENCES complaint_statuses_tbl(status_id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_users_office' AND conrelid = 'citizensense_users_tbl'::regclass) THEN
        ALTER TABLE citizensense_users_tbl ADD CONSTRAINT fk_users_office FOREIGN KEY (office_id) REFERENCES citizensense_offices_tbl(id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_complaints_citizen' AND conrelid = 'complaints_tbl'::regclass) THEN
        ALTER TABLE complaints_tbl ADD CONSTRAINT fk_complaints_citizen FOREIGN KEY (user_id) REFERENCES citizensense_users_tbl(id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_complaints_office' AND conrelid = 'complaints_tbl'::regclass) THEN
        ALTER TABLE complaints_tbl ADD CONSTRAINT fk_complaints_office FOREIGN KEY (office_id) REFERENCES citizensense_offices_tbl(id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_complaints_barangay' AND conrelid = 'complaints_tbl'::regclass) THEN
        ALTER TABLE complaints_tbl ADD CONSTRAINT fk_complaints_barangay FOREIGN KEY (location_id) REFERENCES citizensense_barangays_tbl(id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_notifications_user' AND conrelid = 'citizensense_notifications_tbl'::regclass) THEN
        ALTER TABLE citizensense_notifications_tbl ADD CONSTRAINT fk_notifications_user FOREIGN KEY (user_id) REFERENCES citizensense_users_tbl(id) ON DELETE CASCADE;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_notifications_complaint' AND conrelid = 'citizensense_notifications_tbl'::regclass) THEN
        ALTER TABLE citizensense_notifications_tbl ADD CONSTRAINT fk_notifications_complaint FOREIGN KEY (complaint_id) REFERENCES complaints_tbl(complaint_id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_messages_complaint' AND conrelid = 'citizensense_complaint_messages_tbl'::regclass) THEN
        ALTER TABLE citizensense_complaint_messages_tbl ADD CONSTRAINT fk_messages_complaint FOREIGN KEY (complaint_id) REFERENCES complaints_tbl(complaint_id) ON DELETE CASCADE;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_messages_sender' AND conrelid = 'citizensense_complaint_messages_tbl'::regclass) THEN
        ALTER TABLE citizensense_complaint_messages_tbl ADD CONSTRAINT fk_messages_sender FOREIGN KEY (sender_id) REFERENCES citizensense_users_tbl(id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_activity_actor' AND conrelid = 'citizensense_activity_logs_tbl'::regclass) THEN
        ALTER TABLE citizensense_activity_logs_tbl ADD CONSTRAINT fk_activity_actor FOREIGN KEY (actor_id) REFERENCES citizensense_users_tbl(id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_announcements_creator' AND conrelid = 'citizensense_announcements_tbl'::regclass) THEN
        ALTER TABLE citizensense_announcements_tbl ADD CONSTRAINT fk_announcements_creator FOREIGN KEY (created_by_id) REFERENCES citizensense_users_tbl(id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_security_questions_user' AND conrelid = 'citizensense_security_questions_tbl'::regclass) THEN
        ALTER TABLE citizensense_security_questions_tbl ADD CONSTRAINT fk_security_questions_user FOREIGN KEY (user_id) REFERENCES citizensense_users_tbl(id) ON DELETE CASCADE;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_complaint_offices_complaint' AND conrelid = 'complaint_offices_tbl'::regclass) THEN
        ALTER TABLE complaint_offices_tbl ADD CONSTRAINT fk_complaint_offices_complaint FOREIGN KEY (complaint_id) REFERENCES complaints_tbl(complaint_id) ON DELETE CASCADE;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_complaint_offices_office' AND conrelid = 'complaint_offices_tbl'::regclass) THEN
        ALTER TABLE complaint_offices_tbl ADD CONSTRAINT fk_complaint_offices_office FOREIGN KEY (office_id) REFERENCES citizensense_offices_tbl(id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_responses_complaint' AND conrelid = 'complaint_responses_tbl'::regclass) THEN
        ALTER TABLE complaint_responses_tbl ADD CONSTRAINT fk_responses_complaint FOREIGN KEY (complaint_id) REFERENCES complaints_tbl(complaint_id) ON DELETE CASCADE;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_responses_office' AND conrelid = 'complaint_responses_tbl'::regclass) THEN
        ALTER TABLE complaint_responses_tbl ADD CONSTRAINT fk_responses_office FOREIGN KEY (office_id) REFERENCES citizensense_offices_tbl(id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_responses_staff' AND conrelid = 'complaint_responses_tbl'::regclass) THEN
        ALTER TABLE complaint_responses_tbl ADD CONSTRAINT fk_responses_staff FOREIGN KEY (staff_id) REFERENCES citizensense_users_tbl(id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_corrections_complaint' AND conrelid = 'classification_corrections_tbl'::regclass) THEN
        ALTER TABLE classification_corrections_tbl ADD CONSTRAINT fk_corrections_complaint FOREIGN KEY (complaint_id) REFERENCES complaints_tbl(complaint_id) ON DELETE CASCADE;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_corrections_old_category' AND conrelid = 'classification_corrections_tbl'::regclass) THEN
        ALTER TABLE classification_corrections_tbl ADD CONSTRAINT fk_corrections_old_category FOREIGN KEY (old_category_id) REFERENCES categories_tbl(category_id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_corrections_new_category' AND conrelid = 'classification_corrections_tbl'::regclass) THEN
        ALTER TABLE classification_corrections_tbl ADD CONSTRAINT fk_corrections_new_category FOREIGN KEY (new_category_id) REFERENCES categories_tbl(category_id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_corrections_actor' AND conrelid = 'classification_corrections_tbl'::regclass) THEN
        ALTER TABLE classification_corrections_tbl ADD CONSTRAINT fk_corrections_actor FOREIGN KEY (corrected_by_id) REFERENCES citizensense_users_tbl(id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_corrections_old_office' AND conrelid = 'classification_corrections_tbl'::regclass) THEN
        ALTER TABLE classification_corrections_tbl ADD CONSTRAINT fk_corrections_old_office FOREIGN KEY (old_office_id) REFERENCES citizensense_offices_tbl(id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_corrections_new_office' AND conrelid = 'classification_corrections_tbl'::regclass) THEN
        ALTER TABLE classification_corrections_tbl ADD CONSTRAINT fk_corrections_new_office FOREIGN KEY (new_office_id) REFERENCES citizensense_offices_tbl(id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_attachments_complaint' AND conrelid = 'complaint_attachments_tbl'::regclass) THEN
        ALTER TABLE complaint_attachments_tbl ADD CONSTRAINT fk_attachments_complaint FOREIGN KEY (complaint_id) REFERENCES complaints_tbl(complaint_id) ON DELETE CASCADE;
    END IF;
END $$;

-- ─────────────────────────────────────────────────────────────────────────────
-- Summary of the 18 tables in this standalone schema:
--  1  citizensense_users_tbl
--  2  complaints_tbl
--  3  citizensense_otp_tokens_tbl
--  4  citizensense_notifications_tbl
--  5  citizensense_complaint_messages_tbl
--  6  citizensense_activity_logs_tbl
--  7  citizensense_announcements_tbl
--  8  citizensense_login_attempts_tbl
--  9  citizensense_security_questions_tbl
-- 10  complaint_offices_tbl
-- 11  complaint_responses_tbl
-- 12  classification_corrections_tbl
-- 13  complaint_attachments_tbl
-- 14  citizensense_offices_tbl
-- 15  citizensense_barangays_tbl
-- 16  categories_tbl
-- 17  complaint_statuses_tbl
-- 18  risk_levels_tbl
-- ─────────────────────────────────────────────────────────────────────────────

COMMIT;

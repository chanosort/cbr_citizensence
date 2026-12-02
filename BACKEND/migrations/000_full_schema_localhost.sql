-- ============================================================================
-- CitizenSense — Full 13-Table Schema (PostgreSQL)
-- All table names end with _tbl, matching the production database.
-- Run once on a fresh local database:
--   psql -U postgres -d citizensense_local -f 000_full_schema_localhost.sql
-- ============================================================================

BEGIN;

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

-- ─────────────────────────────────────────────────────────────────────────────
-- Summary of all 13 tables:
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
-- ─────────────────────────────────────────────────────────────────────────────

COMMIT;

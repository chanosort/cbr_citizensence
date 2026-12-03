-- CitizenSense relational integrity: offices, complaints, users, and dependent records.
-- Apply after migrations 000 through 008. Run against the intended PostgreSQL DB.
-- Check existing IDs on the target database before execution. The previous
-- orphan check was against local PostgreSQL, not necessarily the Neon database.

BEGIN;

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

-- users_tbl already exists. Add a stable link to the current account table
-- instead of relying on matching email after the initial backfill.
ALTER TABLE users_tbl ADD COLUMN IF NOT EXISTS citizensense_user_id INTEGER;
UPDATE users_tbl legacy
SET citizensense_user_id = app_user.id
FROM citizensense_users_tbl app_user
WHERE legacy.citizensense_user_id IS NULL
  AND lower(legacy.email) = lower(app_user.email);
CREATE UNIQUE INDEX IF NOT EXISTS uq_users_tbl_citizensense_user_id
    ON users_tbl (citizensense_user_id)
    WHERE citizensense_user_id IS NOT NULL;

-- Keep historical messages, audit rows, corrections, and announcements if an
-- account is removed. The display-name fields preserve the human-readable actor.
ALTER TABLE citizensense_user_access_logs_tbl
    ALTER COLUMN target_user_id DROP NOT NULL,
    ALTER COLUMN changed_by_id DROP NOT NULL;
ALTER TABLE citizensense_user_access_logs_tbl
    DROP CONSTRAINT IF EXISTS citizensense_user_access_logs_tbl_target_user_id_fkey,
    DROP CONSTRAINT IF EXISTS citizensense_user_access_logs_tbl_changed_by_id_fkey;
ALTER TABLE citizensense_complaint_messages_tbl ALTER COLUMN sender_id DROP NOT NULL;
ALTER TABLE complaint_responses_tbl ALTER COLUMN staff_id DROP NOT NULL;
ALTER TABLE classification_corrections_tbl ALTER COLUMN corrected_by_id DROP NOT NULL;
ALTER TABLE citizensense_announcements_tbl ALTER COLUMN created_by_id DROP NOT NULL;

DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_legacy_users_current_user' AND conrelid = 'users_tbl'::regclass) THEN
        ALTER TABLE users_tbl ADD CONSTRAINT fk_legacy_users_current_user
            FOREIGN KEY (citizensense_user_id) REFERENCES citizensense_users_tbl(id) ON DELETE CASCADE;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_users_office' AND conrelid = 'citizensense_users_tbl'::regclass) THEN
        ALTER TABLE citizensense_users_tbl ADD CONSTRAINT fk_users_office
            FOREIGN KEY (office_id) REFERENCES citizensense_offices_tbl(id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_complaints_citizen' AND conrelid = 'complaints_tbl'::regclass) THEN
        ALTER TABLE complaints_tbl ADD CONSTRAINT fk_complaints_citizen
            FOREIGN KEY (user_id) REFERENCES citizensense_users_tbl(id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_complaints_office' AND conrelid = 'complaints_tbl'::regclass) THEN
        ALTER TABLE complaints_tbl ADD CONSTRAINT fk_complaints_office
            FOREIGN KEY (office_id) REFERENCES citizensense_offices_tbl(id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_complaints_barangay' AND conrelid = 'complaints_tbl'::regclass) THEN
        ALTER TABLE complaints_tbl ADD CONSTRAINT fk_complaints_barangay
            FOREIGN KEY (location_id) REFERENCES citizensense_barangays_tbl(id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_notifications_user' AND conrelid = 'citizensense_notifications_tbl'::regclass) THEN
        ALTER TABLE citizensense_notifications_tbl ADD CONSTRAINT fk_notifications_user
            FOREIGN KEY (user_id) REFERENCES citizensense_users_tbl(id) ON DELETE CASCADE;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_notifications_complaint' AND conrelid = 'citizensense_notifications_tbl'::regclass) THEN
        ALTER TABLE citizensense_notifications_tbl ADD CONSTRAINT fk_notifications_complaint
            FOREIGN KEY (complaint_id) REFERENCES complaints_tbl(complaint_id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_messages_complaint' AND conrelid = 'citizensense_complaint_messages_tbl'::regclass) THEN
        ALTER TABLE citizensense_complaint_messages_tbl ADD CONSTRAINT fk_messages_complaint
            FOREIGN KEY (complaint_id) REFERENCES complaints_tbl(complaint_id) ON DELETE CASCADE;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_messages_sender' AND conrelid = 'citizensense_complaint_messages_tbl'::regclass) THEN
        ALTER TABLE citizensense_complaint_messages_tbl ADD CONSTRAINT fk_messages_sender
            FOREIGN KEY (sender_id) REFERENCES citizensense_users_tbl(id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_activity_actor' AND conrelid = 'citizensense_activity_logs_tbl'::regclass) THEN
        ALTER TABLE citizensense_activity_logs_tbl ADD CONSTRAINT fk_activity_actor
            FOREIGN KEY (actor_id) REFERENCES citizensense_users_tbl(id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_announcements_creator' AND conrelid = 'citizensense_announcements_tbl'::regclass) THEN
        ALTER TABLE citizensense_announcements_tbl ADD CONSTRAINT fk_announcements_creator
            FOREIGN KEY (created_by_id) REFERENCES citizensense_users_tbl(id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_security_questions_user' AND conrelid = 'citizensense_security_questions_tbl'::regclass) THEN
        ALTER TABLE citizensense_security_questions_tbl ADD CONSTRAINT fk_security_questions_user
            FOREIGN KEY (user_id) REFERENCES citizensense_users_tbl(id) ON DELETE CASCADE;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_user_access_target' AND conrelid = 'citizensense_user_access_logs_tbl'::regclass) THEN
        ALTER TABLE citizensense_user_access_logs_tbl ADD CONSTRAINT fk_user_access_target
            FOREIGN KEY (target_user_id) REFERENCES citizensense_users_tbl(id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_user_access_actor' AND conrelid = 'citizensense_user_access_logs_tbl'::regclass) THEN
        ALTER TABLE citizensense_user_access_logs_tbl ADD CONSTRAINT fk_user_access_actor
            FOREIGN KEY (changed_by_id) REFERENCES citizensense_users_tbl(id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_attachments_complaint' AND conrelid = 'complaint_attachments_tbl'::regclass) THEN
        ALTER TABLE complaint_attachments_tbl ADD CONSTRAINT fk_attachments_complaint
            FOREIGN KEY (complaint_id) REFERENCES complaints_tbl(complaint_id) ON DELETE CASCADE;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_complaint_offices_complaint' AND conrelid = 'complaint_offices_tbl'::regclass) THEN
        ALTER TABLE complaint_offices_tbl ADD CONSTRAINT fk_complaint_offices_complaint
            FOREIGN KEY (complaint_id) REFERENCES complaints_tbl(complaint_id) ON DELETE CASCADE;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_complaint_offices_office' AND conrelid = 'complaint_offices_tbl'::regclass) THEN
        ALTER TABLE complaint_offices_tbl ADD CONSTRAINT fk_complaint_offices_office
            FOREIGN KEY (office_id) REFERENCES citizensense_offices_tbl(id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_responses_complaint' AND conrelid = 'complaint_responses_tbl'::regclass) THEN
        ALTER TABLE complaint_responses_tbl ADD CONSTRAINT fk_responses_complaint
            FOREIGN KEY (complaint_id) REFERENCES complaints_tbl(complaint_id) ON DELETE CASCADE;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_responses_office' AND conrelid = 'complaint_responses_tbl'::regclass) THEN
        ALTER TABLE complaint_responses_tbl ADD CONSTRAINT fk_responses_office
            FOREIGN KEY (office_id) REFERENCES citizensense_offices_tbl(id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_responses_staff' AND conrelid = 'complaint_responses_tbl'::regclass) THEN
        ALTER TABLE complaint_responses_tbl ADD CONSTRAINT fk_responses_staff
            FOREIGN KEY (staff_id) REFERENCES citizensense_users_tbl(id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_corrections_complaint' AND conrelid = 'classification_corrections_tbl'::regclass) THEN
        ALTER TABLE classification_corrections_tbl ADD CONSTRAINT fk_corrections_complaint
            FOREIGN KEY (complaint_id) REFERENCES complaints_tbl(complaint_id) ON DELETE CASCADE;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_corrections_actor' AND conrelid = 'classification_corrections_tbl'::regclass) THEN
        ALTER TABLE classification_corrections_tbl ADD CONSTRAINT fk_corrections_actor
            FOREIGN KEY (corrected_by_id) REFERENCES citizensense_users_tbl(id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_corrections_old_office' AND conrelid = 'classification_corrections_tbl'::regclass) THEN
        ALTER TABLE classification_corrections_tbl ADD CONSTRAINT fk_corrections_old_office
            FOREIGN KEY (old_office_id) REFERENCES citizensense_offices_tbl(id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_corrections_new_office' AND conrelid = 'classification_corrections_tbl'::regclass) THEN
        ALTER TABLE classification_corrections_tbl ADD CONSTRAINT fk_corrections_new_office
            FOREIGN KEY (new_office_id) REFERENCES citizensense_offices_tbl(id) ON DELETE SET NULL;
    END IF;
END $$;

COMMIT;

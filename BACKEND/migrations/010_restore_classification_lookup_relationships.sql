-- Restore the original category, status, and risk lookup relationships.
-- Apply after migration 009 to the same PostgreSQL database as the backend.

BEGIN;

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

DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_complaints_category' AND conrelid = 'complaints_tbl'::regclass) THEN
        ALTER TABLE complaints_tbl ADD CONSTRAINT fk_complaints_category
            FOREIGN KEY (category_id) REFERENCES categories_tbl(category_id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_complaints_risk_level' AND conrelid = 'complaints_tbl'::regclass) THEN
        ALTER TABLE complaints_tbl ADD CONSTRAINT fk_complaints_risk_level
            FOREIGN KEY (risk_level_id) REFERENCES risk_levels_tbl(risk_level_id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_complaints_status' AND conrelid = 'complaints_tbl'::regclass) THEN
        ALTER TABLE complaints_tbl ADD CONSTRAINT fk_complaints_status
            FOREIGN KEY (status_id) REFERENCES complaint_statuses_tbl(status_id) ON DELETE RESTRICT;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_corrections_old_category' AND conrelid = 'classification_corrections_tbl'::regclass) THEN
        ALTER TABLE classification_corrections_tbl ADD CONSTRAINT fk_corrections_old_category
            FOREIGN KEY (old_category_id) REFERENCES categories_tbl(category_id) ON DELETE SET NULL;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_corrections_new_category' AND conrelid = 'classification_corrections_tbl'::regclass) THEN
        ALTER TABLE classification_corrections_tbl ADD CONSTRAINT fk_corrections_new_category
            FOREIGN KEY (new_category_id) REFERENCES categories_tbl(category_id) ON DELETE SET NULL;
    END IF;
END $$;

COMMIT;

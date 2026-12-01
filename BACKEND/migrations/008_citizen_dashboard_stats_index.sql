-- Additive index for citizen-scoped complaint and date-range aggregates.
-- Run manually in pgAdmin on Neon.
CREATE INDEX IF NOT EXISTS ix_complaints_user_date_submitted
    ON complaints_tbl (user_id, date_submitted);

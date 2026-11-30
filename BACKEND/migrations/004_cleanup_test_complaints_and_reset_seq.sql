-- ============================================================================
-- Migration 004: Review & Clean Up Test Complaints (> 2030) and Reset Sequence
-- Safe review script for PostgreSQL (Neon & Localhost).
--
-- INSTRUCTIONS:
--   1. Run this script as-is in pgAdmin. It ends with ROLLBACK so nothing is
--      deleted or changed until you verify the SELECT output.
--   2. Inspect the SELECT results to confirm every row with complaint_id > 2030
--      is test data (and NOT part of the 2,030 dataset rows 1..2030).
--   3. Only after confirming, change the final ROLLBACK; to COMMIT; and re-run.
-- ============================================================================

BEGIN;

-- 1. Preview every row with complaint_id > 2030 before any DELETE
SELECT
    complaint_id,
    date_submitted,
    title,
    status,
    user_id,
    description
FROM complaints_tbl
WHERE complaint_id > 2030
ORDER BY complaint_id ASC;

-- 2. Delete dependent rows for test complaints (complaint_id > 2030)
DELETE FROM complaint_attachments_tbl
WHERE complaint_id > 2030;

DELETE FROM complaint_responses_tbl
WHERE complaint_id > 2030;

DELETE FROM complaint_offices_tbl
WHERE complaint_id > 2030;

DELETE FROM classification_corrections_tbl
WHERE complaint_id > 2030;

DELETE FROM citizensense_complaint_messages_tbl
WHERE complaint_id > 2030;

DELETE FROM citizensense_notifications_tbl
WHERE complaint_id > 2030;

-- 3. Delete the test complaints themselves
DELETE FROM complaints_tbl
WHERE complaint_id > 2030;

-- 4. Verify MAX(complaint_id) = 2030, then reset the IDENTITY/serial sequence
--    so the next inserted complaint gets complaint_id = 2031.
DO $$
DECLARE
    v_max_id INTEGER;
    v_seq_name TEXT;
BEGIN
    SELECT MAX(complaint_id) INTO v_max_id FROM complaints_tbl;
    IF v_max_id IS DISTINCT FROM 2030 THEN
        RAISE EXCEPTION 'Aborting sequence reset: expected MAX(complaint_id) = 2030, found %', v_max_id;
    END IF;

    v_seq_name := pg_get_serial_sequence('complaints_tbl', 'complaint_id');
    IF v_seq_name IS NULL THEN
        RAISE EXCEPTION 'Could not locate sequence for complaints_tbl.complaint_id';
    END IF;

    PERFORM setval(v_seq_name, 2030, true);
    RAISE NOTICE 'Sequence % reset to 2030; next complaint_id will be 2031.', v_seq_name;
END $$;

-- Keep as ROLLBACK by default for safe review. Change to COMMIT; when ready.
ROLLBACK;

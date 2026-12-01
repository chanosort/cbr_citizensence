-- ============================================================================
-- Migration 006: Strip complaint numbers from stored citizen notifications
-- Review in pgAdmin before changing ROLLBACK to COMMIT. Do NOT run blindly.
-- ============================================================================

BEGIN;

-- Preview affected citizen notification rows first:
SELECT n.id, n.user_id, n.complaint_id, n.text AS old_text
FROM citizensense_notifications_tbl n
JOIN citizensense_users_tbl u ON u.id = n.user_id
WHERE u.role = 'citizen'
  AND (
      n.text ~* '\m(complaint|ref(erence)?|no\.?|id)\s*(#|:)?\s*\d+\M'
      OR n.text ~* '\mCS-\d+\M'
      OR n.text ~ '#\d+\M'
  )
ORDER BY n.id DESC;

-- Replace complaint reference numbers in stored citizen notifications:
UPDATE citizensense_notifications_tbl n
SET text = TRIM(
    REGEXP_REPLACE(
        REGEXP_REPLACE(
            REGEXP_REPLACE(
                REGEXP_REPLACE(
                    n.text,
                    '(?i)\m(complaint|ref(erence)?|no\.?|id)\s*(#|:)?\s*\d+\M',
                    'your complaint',
                    'g'
                ),
                '(?i)\mCS-\d+\M',
                'your complaint',
                'g'
            ),
            '\s*#\d+\M',
            '',
            'g'
        ),
        '\s{2,}',
        ' ',
        'g'
    )
)
FROM citizensense_users_tbl u
WHERE u.id = n.user_id
  AND u.role = 'citizen'
  AND (
      n.text ~* '\m(complaint|ref(erence)?|no\.?|id)\s*(#|:)?\s*\d+\M'
      OR n.text ~* '\mCS-\d+\M'
      OR n.text ~ '#\d+\M'
  );

-- Keep on ROLLBACK by default for safety. Change to COMMIT after reviewing SELECT output.
ROLLBACK;

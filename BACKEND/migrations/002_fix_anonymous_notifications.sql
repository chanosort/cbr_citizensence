-- ============================================================================
-- Migration 002: Scrub citizen names from staff-facing notifications
-- Safe, idempotent update for PostgreSQL (Neon & Localhost).
-- Staff are not allowed to see citizen names (anonymous to staff); admins keep
-- seeing citizen names on normal complaints.
-- Review the SELECT preview first if desired, then run in pgAdmin.
-- ============================================================================

BEGIN;

UPDATE citizensense_notifications_tbl n
SET text = regexp_replace(n.text, 'submitted by .+\.$', 'submitted by Anonymous Citizen.')
FROM citizensense_users_tbl u
WHERE n.user_id = u.id
  AND u.role = 'staff'
  AND n.type = 'new_complaint'
  AND n.text ~ 'submitted by .+\.$'
  AND n.text NOT LIKE '%submitted by Anonymous Citizen.';

COMMIT;

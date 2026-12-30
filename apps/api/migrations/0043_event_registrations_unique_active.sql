-- Enforce database-level uniqueness of active athlete registrations per event.
-- Prevents race-condition duplicate registrations while preserving historical
-- REJECTED, CANCELLED, and WITHDRAWN rows (and allowing re-registration after withdrawal).

CREATE UNIQUE INDEX IF NOT EXISTS "idx_event_registrations_active_event_athlete_unique"
  ON "event_registrations" ("event_id", "athlete_id")
  WHERE "status" NOT IN ('REJECTED', 'CANCELLED', 'WITHDRAWN');

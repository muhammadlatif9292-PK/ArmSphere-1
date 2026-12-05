-- Migration 0029: Persist Tournament 5 Schedule Milestones (Reg Opens, Reg Closes, Weigh-In Window, Competition Start, Finals & Awards)
-- Ensures Stage 01 milestones survive restarts and sync live to Athlete Important Dates & Deadlines.

BEGIN;

ALTER TABLE events
  ADD COLUMN IF NOT EXISTS schedule_milestones JSONB;

COMMIT;

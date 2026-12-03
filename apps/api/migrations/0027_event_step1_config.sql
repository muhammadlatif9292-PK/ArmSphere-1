-- Migration 0027: Persist Tournament Stage 01 Config (Divisions, Tables, Assigned Referees) in PostgreSQL
-- Ensures Stage 01 setup including selected table referees survives restarts, navigation, and multi-device reloads.

BEGIN;

ALTER TABLE events
  ADD COLUMN IF NOT EXISTS step1_config JSONB;

COMMIT;

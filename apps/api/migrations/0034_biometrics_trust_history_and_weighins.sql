-- Pass 3: Complete Physical Biometrics Trust Status, Measurement History & Official Weigh-In Unit Separation
-- Additive, non-destructive PostgreSQL migration.

ALTER TABLE "athlete_biometrics"
  ADD COLUMN IF NOT EXISTS "canonical_unit" varchar(10) NOT NULL DEFAULT 'cm',
  ADD COLUMN IF NOT EXISTS "verification_status" varchar(40) NOT NULL DEFAULT 'SELF_REPORTED',
  ADD COLUMN IF NOT EXISTS "measurement_source" varchar(40) NOT NULL DEFAULT 'SELF_REPORTED',
  ADD COLUMN IF NOT EXISTS "verified_by" uuid REFERENCES "users"("id"),
  ADD COLUMN IF NOT EXISTS "verified_at" timestamp,
  ADD COLUMN IF NOT EXISTS "verified_event_id" uuid,
  ADD COLUMN IF NOT EXISTS "version" integer NOT NULL DEFAULT 1,
  ADD COLUMN IF NOT EXISTS "last_idempotency_key" varchar(255);

CREATE TABLE IF NOT EXISTS "athlete_biometric_history" (
  "id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
  "athlete_id" uuid NOT NULL REFERENCES "users"("id"),
  "field_name" varchar(64) NOT NULL,
  "previous_value" real,
  "new_value" real,
  "canonical_unit" varchar(10) NOT NULL DEFAULT 'cm',
  "source" varchar(40) NOT NULL DEFAULT 'SELF_REPORTED',
  "verification_status" varchar(40) NOT NULL DEFAULT 'SELF_REPORTED',
  "updated_by" uuid NOT NULL REFERENCES "users"("id"),
  "verified_by_official_id" uuid REFERENCES "users"("id"),
  "event_id" uuid,
  "idempotency_key" varchar(255),
  "created_at" timestamp DEFAULT now() NOT NULL
);

CREATE INDEX IF NOT EXISTS "idx_athlete_biometric_history_athlete_created"
  ON "athlete_biometric_history" ("athlete_id", "created_at" DESC);

CREATE INDEX IF NOT EXISTS "idx_athlete_biometric_history_idem"
  ON "athlete_biometric_history" ("athlete_id", "idempotency_key");

-- Record canonical weight unit explicitly on event-scoped official weigh-in records
-- while keeping official event weigh-ins strictly separate from anthropometric measurements.
ALTER TABLE "official_weighins"
  ADD COLUMN IF NOT EXISTS "unit" varchar(10) NOT NULL DEFAULT 'kg';

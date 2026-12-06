-- Migration 0031: Match Integrity Engine, Per-Arm Cooldowns, Duplicate Locks & Audited 48-Hour Referee Overrides

ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "match_context" varchar(32) NOT NULL DEFAULT 'STANDALONE';
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "tournament_id" uuid REFERENCES "events"("id") ON DELETE SET NULL;
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "division_key" varchar(120);
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "round_number" integer;
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "tournament_bout_id" varchar(120);
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "team_challenge_bout_id" varchar(120);
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "pair_fingerprint" varchar(160);

ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "athlete_a_elo_before" integer;
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "athlete_a_elo_after" integer;
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "athlete_a_elo_delta" integer;
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "athlete_b_elo_before" integer;
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "athlete_b_elo_after" integer;
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "athlete_b_elo_delta" integer;

ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "overrides_match_id" uuid REFERENCES "matches"("id") ON DELETE SET NULL;
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "superseded_by_match_id" uuid REFERENCES "matches"("id") ON DELETE SET NULL;
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "override_reason" text;
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "overridden_at" timestamptz;
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "overridden_by_user_id" uuid REFERENCES "users"("id") ON DELETE SET NULL;

-- Backfill canonical pair_fingerprint on existing matches
UPDATE "matches"
SET "pair_fingerprint" = LEAST("challenger_id"::text, "opponent_id"::text) || ':' || GREATEST("challenger_id"::text, "opponent_id"::text) || ':' || UPPER("arm")
WHERE "pair_fingerprint" IS NULL;

-- Lookup and idempotency indexes
CREATE UNIQUE INDEX IF NOT EXISTS "idx_matches_idempotency_key_partial"
  ON "matches" ("idempotency_key")
  WHERE "idempotency_key" IS NOT NULL;

CREATE INDEX IF NOT EXISTS "idx_matches_pair_fingerprint_created_at"
  ON "matches" ("pair_fingerprint", "created_at" DESC);

CREATE INDEX IF NOT EXISTS "idx_matches_match_context"
  ON "matches" ("match_context");

CREATE INDEX IF NOT EXISTS "idx_matches_tournament_id"
  ON "matches" ("tournament_id");

CREATE INDEX IF NOT EXISTS "idx_matches_overrides_match_id"
  ON "matches" ("overrides_match_id");

CREATE INDEX IF NOT EXISTS "idx_matches_superseded_by_match_id"
  ON "matches" ("superseded_by_match_id");

-- Partial unique indexes enforcing only ONE active (non-overridden, non-void) match per tournament/team-challenge bout
CREATE UNIQUE INDEX IF NOT EXISTS "idx_matches_active_tournament_bout"
  ON "matches" ("tournament_id", "tournament_bout_id")
  WHERE "tournament_id" IS NOT NULL
    AND "tournament_bout_id" IS NOT NULL
    AND "status" NOT IN ('OVERRIDDEN', 'VOID', 'VOIDED');

CREATE UNIQUE INDEX IF NOT EXISTS "idx_matches_active_tournament_round_pair"
  ON "matches" ("tournament_id", "division_key", "round_number", "pair_fingerprint")
  WHERE "tournament_id" IS NOT NULL
    AND "division_key" IS NOT NULL
    AND "round_number" IS NOT NULL
    AND "pair_fingerprint" IS NOT NULL
    AND "status" NOT IN ('OVERRIDDEN', 'VOID', 'VOIDED');

CREATE UNIQUE INDEX IF NOT EXISTS "idx_matches_active_team_challenge_bout"
  ON "matches" ("team_challenge_bout_id")
  WHERE "team_challenge_bout_id" IS NOT NULL
    AND "status" NOT IN ('OVERRIDDEN', 'VOID', 'VOIDED');

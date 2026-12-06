-- 0032_club_wars_team_challenges.sql
-- Block 3A: Team-vs-Team Challenges (Club Wars) Database Foundation & State Machine

-- 1. Extend teams table with Club War aggregate record counters (idempotent)
ALTER TABLE "teams" ADD COLUMN IF NOT EXISTS "wins" INTEGER NOT NULL DEFAULT 0;
ALTER TABLE "teams" ADD COLUMN IF NOT EXISTS "losses" INTEGER NOT NULL DEFAULT 0;
ALTER TABLE "teams" ADD COLUMN IF NOT EXISTS "draws" INTEGER NOT NULL DEFAULT 0;
ALTER TABLE "teams" ADD COLUMN IF NOT EXISTS "club_war_wins" INTEGER NOT NULL DEFAULT 0;
ALTER TABLE "teams" ADD COLUMN IF NOT EXISTS "club_war_losses" INTEGER NOT NULL DEFAULT 0;
ALTER TABLE "teams" ADD COLUMN IF NOT EXISTS "club_war_draws" INTEGER NOT NULL DEFAULT 0;

-- 2. Create team_challenges table (idempotent)
CREATE TABLE IF NOT EXISTS "team_challenges" (
  "id" UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  "challenger_team_id" UUID NOT NULL REFERENCES "teams"("id") ON DELETE CASCADE,
  "opponent_team_id" UUID NOT NULL REFERENCES "teams"("id") ON DELETE CASCADE,
  "mode" VARCHAR(30) NOT NULL DEFAULT 'FRIENDLY',
  "status" VARCHAR(40) NOT NULL DEFAULT 'PENDING_MIRROR',
  "created_by_user_id" UUID NOT NULL REFERENCES "users"("id") ON DELETE CASCADE,
  "referee_user_id" UUID REFERENCES "users"("id") ON DELETE SET NULL,
  "referee_status" VARCHAR(30) NOT NULL DEFAULT 'NONE',
  "proposed_scheduled_at" TIMESTAMP,
  "proposed_venue" VARCHAR(255),
  "proposed_city" VARCHAR(120),
  "schedule_proposed_by_team_id" UUID REFERENCES "teams"("id") ON DELETE SET NULL,
  "schedule_confirmed_by_challenger" BOOLEAN NOT NULL DEFAULT false,
  "schedule_confirmed_by_opponent" BOOLEAN NOT NULL DEFAULT false,
  "counter_proposed_by_team_id" UUID REFERENCES "teams"("id") ON DELETE SET NULL,
  "scorecard_submitted_by_team_id" UUID REFERENCES "teams"("id") ON DELETE SET NULL,
  "challenger_score" INTEGER NOT NULL DEFAULT 0,
  "opponent_score" INTEGER NOT NULL DEFAULT 0,
  "winner_team_id" UUID REFERENCES "teams"("id") ON DELETE SET NULL,
  "notes" TEXT,
  "completed_at" TIMESTAMP,
  "created_at" TIMESTAMP NOT NULL DEFAULT NOW(),
  "updated_at" TIMESTAMP NOT NULL DEFAULT NOW(),
  CONSTRAINT "chk_team_challenges_distinct_teams" CHECK ("challenger_team_id" != "opponent_team_id"),
  CONSTRAINT "chk_team_challenges_mode" CHECK ("mode" IN ('FRIENDLY', 'OFFICIAL_RATED')),
  CONSTRAINT "chk_team_challenges_status" CHECK ("status" IN (
    'PENDING_MIRROR',
    'COUNTER_PROPOSED',
    'LINEUP_LOCKED',
    'SCHEDULE_PROPOSED',
    'SCHEDULED',
    'IN_PROGRESS',
    'SCORECARD_PENDING',
    'COMPLETED',
    'DECLINED',
    'CANCELLED'
  )),
  CONSTRAINT "chk_team_challenges_referee_status" CHECK ("referee_status" IN ('NONE', 'INVITED', 'ACCEPTED', 'DECLINED'))
);

-- 3. Create team_challenge_bouts table (idempotent)
CREATE TABLE IF NOT EXISTS "team_challenge_bouts" (
  "id" UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  "challenge_id" UUID NOT NULL REFERENCES "team_challenges"("id") ON DELETE CASCADE,
  "bout_order" INTEGER NOT NULL DEFAULT 1,
  "arm" VARCHAR(10) NOT NULL,
  "weight_category" VARCHAR(60) NOT NULL DEFAULT 'Open',
  "challenger_athlete_id" UUID NOT NULL REFERENCES "athlete_profiles"("id") ON DELETE CASCADE,
  "opponent_athlete_id" UUID REFERENCES "athlete_profiles"("id") ON DELETE SET NULL,
  "challenger_readiness" VARCHAR(20) NOT NULL DEFAULT 'PENDING',
  "opponent_readiness" VARCHAR(20) NOT NULL DEFAULT 'PENDING',
  "status" VARCHAR(30) NOT NULL DEFAULT 'NOMINATED',
  "challenger_qr_verified" BOOLEAN NOT NULL DEFAULT false,
  "opponent_qr_verified" BOOLEAN NOT NULL DEFAULT false,
  "winner_side" VARCHAR(20),
  "winner_athlete_id" UUID REFERENCES "athlete_profiles"("id") ON DELETE SET NULL,
  "score_challenger" INTEGER,
  "score_opponent" INTEGER,
  "match_id" UUID REFERENCES "matches"("id") ON DELETE SET NULL,
  "created_at" TIMESTAMP NOT NULL DEFAULT NOW(),
  "updated_at" TIMESTAMP NOT NULL DEFAULT NOW(),
  CONSTRAINT "chk_team_challenge_bouts_arm" CHECK ("arm" IN ('RIGHT', 'LEFT')),
  CONSTRAINT "chk_team_challenge_bouts_challenger_readiness" CHECK ("challenger_readiness" IN ('PENDING', 'READY', 'UNAVAILABLE')),
  CONSTRAINT "chk_team_challenge_bouts_opponent_readiness" CHECK ("opponent_readiness" IN ('PENDING', 'READY', 'UNAVAILABLE')),
  CONSTRAINT "chk_team_challenge_bouts_status" CHECK ("status" IN ('NOMINATED', 'MATCHED', 'READY', 'COMPLETED', 'DROPPED')),
  CONSTRAINT "chk_team_challenge_bouts_winner_side" CHECK ("winner_side" IS NULL OR "winner_side" IN ('CHALLENGER', 'OPPONENT'))
);

-- 4. Performance & Lookup Indexes (idempotent)
CREATE INDEX IF NOT EXISTS "idx_team_challenges_challenger_team" ON "team_challenges" ("challenger_team_id", "status");
CREATE INDEX IF NOT EXISTS "idx_team_challenges_opponent_team" ON "team_challenges" ("opponent_team_id", "status");
CREATE INDEX IF NOT EXISTS "idx_team_challenges_referee" ON "team_challenges" ("referee_user_id", "referee_status");
CREATE INDEX IF NOT EXISTS "idx_team_challenge_bouts_challenge" ON "team_challenge_bouts" ("challenge_id", "bout_order");

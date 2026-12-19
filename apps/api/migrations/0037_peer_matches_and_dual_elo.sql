-- Migration 0037: PEER-MATCH-02 — Dual ELO (Overall vs Official) & Independent Peer-Confirmed Matches
-- Idempotent migration extending athlete_profiles and matches without duplicate tables or data loss.

ALTER TABLE "athlete_profiles"
  ADD COLUMN IF NOT EXISTS "overall_left_arm_elo" integer DEFAULT 1000 NOT NULL;
--> statement-breakpoint

ALTER TABLE "athlete_profiles"
  ADD COLUMN IF NOT EXISTS "overall_right_arm_elo" integer DEFAULT 1000 NOT NULL;
--> statement-breakpoint

-- Initialize Overall ELO from existing Official Verified ELO once where baseline differs
UPDATE "athlete_profiles"
SET
  "overall_left_arm_elo" = "left_arm_elo",
  "overall_right_arm_elo" = "right_arm_elo"
WHERE
  "overall_left_arm_elo" = 1000
  AND "overall_right_arm_elo" = 1000
  AND ("left_arm_elo" <> 1000 OR "right_arm_elo" <> 1000);
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_athlete_profiles_overall_right_elo" ON "athlete_profiles" ("overall_right_arm_elo");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_athlete_profiles_overall_left_elo" ON "athlete_profiles" ("overall_left_arm_elo");
--> statement-breakpoint

-- Allow referee_id to be NULL for unrefereed PEER_UNVERIFIED 1v1 matches
ALTER TABLE "matches"
  ALTER COLUMN "referee_id" DROP NOT NULL;
--> statement-breakpoint

ALTER TABLE "matches"
  ADD COLUMN IF NOT EXISTS "verification_tier" varchar(32) DEFAULT 'OFFICIAL_SANCTIONED' NOT NULL;
--> statement-breakpoint

ALTER TABLE "matches"
  ADD COLUMN IF NOT EXISTS "initiated_by_user_id" uuid;
--> statement-breakpoint

ALTER TABLE "matches"
  ADD COLUMN IF NOT EXISTS "awaiting_action_by_user_id" uuid;
--> statement-breakpoint

ALTER TABLE "matches"
  ADD COLUMN IF NOT EXISTS "last_proposal_by_user_id" uuid;
--> statement-breakpoint

ALTER TABLE "matches"
  ADD COLUMN IF NOT EXISTS "last_proposal_note" text;
--> statement-breakpoint

ALTER TABLE "matches"
  ADD COLUMN IF NOT EXISTS "format_rounds" integer;
--> statement-breakpoint

ALTER TABLE "matches"
  ADD COLUMN IF NOT EXISTS "counter_round" integer DEFAULT 0 NOT NULL;
--> statement-breakpoint

ALTER TABLE "matches"
  ADD COLUMN IF NOT EXISTS "expires_at" timestamp;
--> statement-breakpoint

ALTER TABLE "matches"
  ADD COLUMN IF NOT EXISTS "peer_confirmed_at" timestamp;
--> statement-breakpoint

DO $$ BEGIN
  ALTER TABLE "matches"
    ADD CONSTRAINT "matches_initiated_by_user_id_users_id_fk" FOREIGN KEY ("initiated_by_user_id") REFERENCES "users"("id");
EXCEPTION
  WHEN duplicate_object THEN NULL;
END $$;
--> statement-breakpoint

DO $$ BEGIN
  ALTER TABLE "matches"
    ADD CONSTRAINT "matches_awaiting_action_by_user_id_users_id_fk" FOREIGN KEY ("awaiting_action_by_user_id") REFERENCES "users"("id");
EXCEPTION
  WHEN duplicate_object THEN NULL;
END $$;
--> statement-breakpoint

DO $$ BEGIN
  ALTER TABLE "matches"
    ADD CONSTRAINT "matches_last_proposal_by_user_id_users_id_fk" FOREIGN KEY ("last_proposal_by_user_id") REFERENCES "users"("id");
EXCEPTION
  WHEN duplicate_object THEN NULL;
END $$;
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_matches_verification_tier" ON "matches" ("verification_tier");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_matches_awaiting_action_by_user_id" ON "matches" ("awaiting_action_by_user_id");
--> statement-breakpoint

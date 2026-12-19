-- Migration 0038: Launch Hub Phase A — Waitlist, Positions, Claims, Campaign Config & Cosmetic Theme Entitlements
-- Idempotent migration introducing server-authoritative waitlist and theme entitlement tables.
-- Default campaign starts DISABLED (enabled = false, launch_at_utc = NULL) to enforce the email release gate
-- and "Coming soon" mode until the owner explicitly configures Resend and enables registration.

CREATE TABLE IF NOT EXISTS "launch_campaigns" (
  "id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
  "slug" varchar(64) NOT NULL,
  "launch_at_utc" timestamptz,
  "founder_cap" integer DEFAULT 50 NOT NULL,
  "launch_window_days" integer DEFAULT 30 NOT NULL,
  "enabled" boolean DEFAULT false NOT NULL,
  "next_position" integer DEFAULT 1 NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  CONSTRAINT "launch_campaigns_slug_unique" UNIQUE ("slug"),
  CONSTRAINT "launch_campaigns_founder_cap_positive" CHECK ("founder_cap" >= 1),
  CONSTRAINT "launch_campaigns_launch_window_days_positive" CHECK ("launch_window_days" >= 1),
  CONSTRAINT "launch_campaigns_next_position_positive" CHECK ("next_position" >= 1)
);
--> statement-breakpoint

CREATE TABLE IF NOT EXISTS "waitlist_entries" (
  "id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
  "campaign_id" uuid NOT NULL,
  "email" varchar(320) NOT NULL,
  "display_name" varchar(120),
  "role_interest" varchar(50),
  "status" varchar(32) DEFAULT 'pending_verification' NOT NULL,
  "verification_token_hash" varchar(64),
  "verification_sent_at" timestamp,
  "verification_expires_at" timestamp,
  "verified_at" timestamp,
  "claim_token_hash" varchar(64),
  "claim_token_sent_at" timestamp,
  "claim_token_expires_at" timestamp,
  "consent_marketing" boolean DEFAULT false NOT NULL,
  "public_display_opt_in" boolean DEFAULT false NOT NULL,
  "rejected_reason" text,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  CONSTRAINT "waitlist_entries_email_unique" UNIQUE ("email"),
  CONSTRAINT "waitlist_entries_status_check" CHECK ("status" IN ('pending_verification', 'verified', 'claimed', 'rejected')),
  CONSTRAINT "waitlist_entries_email_normalized" CHECK ("email" = lower(btrim("email")))
);
--> statement-breakpoint

DO $$ BEGIN
  ALTER TABLE "waitlist_entries"
    ADD CONSTRAINT "waitlist_entries_campaign_id_launch_campaigns_id_fk"
    FOREIGN KEY ("campaign_id") REFERENCES "launch_campaigns"("id");
EXCEPTION
  WHEN duplicate_object THEN NULL;
END $$;
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_waitlist_entries_campaign_id" ON "waitlist_entries" ("campaign_id");
--> statement-breakpoint
CREATE INDEX IF NOT EXISTS "idx_waitlist_entries_status" ON "waitlist_entries" ("status");
--> statement-breakpoint
CREATE INDEX IF NOT EXISTS "idx_waitlist_entries_created_at" ON "waitlist_entries" ("created_at");
--> statement-breakpoint
CREATE UNIQUE INDEX IF NOT EXISTS "idx_waitlist_entries_verification_token_hash"
  ON "waitlist_entries" ("verification_token_hash")
  WHERE "verification_token_hash" IS NOT NULL;
--> statement-breakpoint
CREATE UNIQUE INDEX IF NOT EXISTS "idx_waitlist_entries_claim_token_hash"
  ON "waitlist_entries" ("claim_token_hash")
  WHERE "claim_token_hash" IS NOT NULL;
--> statement-breakpoint

CREATE TABLE IF NOT EXISTS "waitlist_positions" (
  "id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
  "entry_id" uuid NOT NULL,
  "campaign_id" uuid NOT NULL,
  "position" integer NOT NULL,
  "founder" boolean DEFAULT false NOT NULL,
  "founder_number" integer,
  "assigned_at" timestamp DEFAULT now() NOT NULL,
  CONSTRAINT "waitlist_positions_entry_id_unique" UNIQUE ("entry_id"),
  CONSTRAINT "waitlist_positions_position_positive" CHECK ("position" >= 1),
  CONSTRAINT "waitlist_positions_founder_number_consistency" CHECK (
    ("founder" = false AND "founder_number" IS NULL)
    OR ("founder" = true AND "founder_number" IS NOT NULL AND "founder_number" >= 1)
  )
);
--> statement-breakpoint

DO $$ BEGIN
  ALTER TABLE "waitlist_positions"
    ADD CONSTRAINT "waitlist_positions_entry_id_waitlist_entries_id_fk"
    FOREIGN KEY ("entry_id") REFERENCES "waitlist_entries"("id") ON DELETE cascade;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END $$;
--> statement-breakpoint

DO $$ BEGIN
  ALTER TABLE "waitlist_positions"
    ADD CONSTRAINT "waitlist_positions_campaign_id_launch_campaigns_id_fk"
    FOREIGN KEY ("campaign_id") REFERENCES "launch_campaigns"("id");
EXCEPTION
  WHEN duplicate_object THEN NULL;
END $$;
--> statement-breakpoint

CREATE UNIQUE INDEX IF NOT EXISTS "idx_waitlist_positions_campaign_position"
  ON "waitlist_positions" ("campaign_id", "position");
--> statement-breakpoint
CREATE UNIQUE INDEX IF NOT EXISTS "idx_waitlist_positions_campaign_founder_number"
  ON "waitlist_positions" ("campaign_id", "founder_number")
  WHERE "founder_number" IS NOT NULL;
--> statement-breakpoint
CREATE INDEX IF NOT EXISTS "idx_waitlist_positions_founder" ON "waitlist_positions" ("founder");
--> statement-breakpoint

CREATE TABLE IF NOT EXISTS "waitlist_claims" (
  "id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
  "entry_id" uuid NOT NULL,
  "user_id" uuid NOT NULL,
  "claim_token_hash" varchar(64),
  "claimed_at" timestamp DEFAULT now() NOT NULL,
  CONSTRAINT "waitlist_claims_entry_id_unique" UNIQUE ("entry_id"),
  CONSTRAINT "waitlist_claims_user_id_unique" UNIQUE ("user_id")
);
--> statement-breakpoint

DO $$ BEGIN
  ALTER TABLE "waitlist_claims"
    ADD CONSTRAINT "waitlist_claims_entry_id_waitlist_entries_id_fk"
    FOREIGN KEY ("entry_id") REFERENCES "waitlist_entries"("id") ON DELETE cascade;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END $$;
--> statement-breakpoint

DO $$ BEGIN
  ALTER TABLE "waitlist_claims"
    ADD CONSTRAINT "waitlist_claims_user_id_users_id_fk"
    FOREIGN KEY ("user_id") REFERENCES "users"("id");
EXCEPTION
  WHEN duplicate_object THEN NULL;
END $$;
--> statement-breakpoint

CREATE UNIQUE INDEX IF NOT EXISTS "idx_waitlist_claims_claim_token_hash"
  ON "waitlist_claims" ("claim_token_hash")
  WHERE "claim_token_hash" IS NOT NULL;
--> statement-breakpoint

CREATE TABLE IF NOT EXISTS "theme_entitlements" (
  "id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "theme_id" varchar(50) NOT NULL,
  "source" varchar(32) NOT NULL,
  "founder_number" integer,
  "waitlist_entry_id" uuid,
  "granted_by_user_id" uuid,
  "reason" text,
  "revoked_at" timestamp,
  "granted_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  CONSTRAINT "theme_entitlements_theme_id_check" CHECK ("theme_id" IN ('forged_mythic')),
  CONSTRAINT "theme_entitlements_source_check" CHECK ("source" IN ('founder_50', 'launch_wave', 'admin_grant')),
  CONSTRAINT "theme_entitlements_founder_number_check" CHECK (
    ("source" = 'founder_50' AND "founder_number" IS NOT NULL AND "founder_number" >= 1)
    OR ("source" <> 'founder_50' AND "founder_number" IS NULL)
  )
);
--> statement-breakpoint

DO $$ BEGIN
  ALTER TABLE "theme_entitlements"
    ADD CONSTRAINT "theme_entitlements_user_id_users_id_fk"
    FOREIGN KEY ("user_id") REFERENCES "users"("id");
EXCEPTION
  WHEN duplicate_object THEN NULL;
END $$;
--> statement-breakpoint

DO $$ BEGIN
  ALTER TABLE "theme_entitlements"
    ADD CONSTRAINT "theme_entitlements_waitlist_entry_id_waitlist_entries_id_fk"
    FOREIGN KEY ("waitlist_entry_id") REFERENCES "waitlist_entries"("id") ON DELETE set null;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END $$;
--> statement-breakpoint

DO $$ BEGIN
  ALTER TABLE "theme_entitlements"
    ADD CONSTRAINT "theme_entitlements_granted_by_user_id_users_id_fk"
    FOREIGN KEY ("granted_by_user_id") REFERENCES "users"("id");
EXCEPTION
  WHEN duplicate_object THEN NULL;
END $$;
--> statement-breakpoint

CREATE UNIQUE INDEX IF NOT EXISTS "idx_theme_entitlements_user_theme"
  ON "theme_entitlements" ("user_id", "theme_id");
--> statement-breakpoint
CREATE UNIQUE INDEX IF NOT EXISTS "idx_theme_entitlements_founder_number"
  ON "theme_entitlements" ("founder_number")
  WHERE "founder_number" IS NOT NULL;
--> statement-breakpoint
CREATE INDEX IF NOT EXISTS "idx_theme_entitlements_source" ON "theme_entitlements" ("source");
--> statement-breakpoint

-- Seed the default Launch Hub campaign in fail-closed "Coming soon" mode (zero fake users/counts).
INSERT INTO "launch_campaigns" ("slug", "launch_at_utc", "founder_cap", "launch_window_days", "enabled", "next_position")
VALUES ('launch-hub', NULL, 50, 30, false, 1)
ON CONFLICT ("slug") DO NOTHING;
--> statement-breakpoint

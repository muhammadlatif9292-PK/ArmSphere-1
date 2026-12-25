-- Launch Strategy Simplification: Pre-launch email interest submissions & honest aggregate counter.
-- Additive and non-destructive: preserves existing launch_campaigns, waitlist_*, and theme_entitlements tables.

CREATE TABLE IF NOT EXISTS "launch_interest_submissions" (
  "id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
  "email" varchar(320) NOT NULL,
  "created_at" timestamptz DEFAULT now() NOT NULL,
  CONSTRAINT "launch_interest_submissions_email_unique" UNIQUE ("email"),
  CONSTRAINT "launch_interest_submissions_email_normalized" CHECK ("email" = lower(btrim("email")))
);
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_launch_interest_submissions_created_at"
  ON "launch_interest_submissions" ("created_at");

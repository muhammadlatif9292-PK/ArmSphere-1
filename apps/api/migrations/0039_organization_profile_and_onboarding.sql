-- Migration 0039: ORG-CERT-02 — Organization profile metadata, abbreviation, bio, social handle, and onboarding completion timestamp
-- Additive, idempotent, and backward-compatible with all existing organizations.

ALTER TABLE "organizations"
  ADD COLUMN IF NOT EXISTS "abbreviation" varchar(16);
--> statement-breakpoint

ALTER TABLE "organizations"
  ADD COLUMN IF NOT EXISTS "bio" text;
--> statement-breakpoint

ALTER TABLE "organizations"
  ADD COLUMN IF NOT EXISTS "social_handle" varchar(160);
--> statement-breakpoint

ALTER TABLE "organizations"
  ADD COLUMN IF NOT EXISTS "onboarding_completed_at" timestamp;
--> statement-breakpoint

-- Preserve already-onboarded organizations (e.g. live leagues) so returning operators go straight to the Executive Deck.
UPDATE "organizations"
SET "onboarding_completed_at" = COALESCE("updated_at", "created_at", now())
WHERE "is_onboarded" = true
  AND "onboarding_completed_at" IS NULL;
--> statement-breakpoint

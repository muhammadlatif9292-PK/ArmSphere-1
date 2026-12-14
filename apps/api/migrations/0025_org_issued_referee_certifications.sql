-- Idempotent migration for real organization-issued referee certifications & targeted role applications
--
-- Creates the "organizations" table. It is defined in the shared drizzle schema
-- (packages/db-schema) but was never added to this migration chain, so any fresh
-- database failed here on the FKs below with: relation "organizations" does not exist.
-- pkr_payment_config is intentionally absent: migration 0035 adds it idempotently.

CREATE TABLE IF NOT EXISTS "organizations" (
  "id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
  "name" varchar(255) NOT NULL,
  "slug" varchar(255) NOT NULL,
  "access_code_hash" text NOT NULL,
  "president_name" varchar(255),
  "foundation_date" timestamp,
  "province" varchar(100) NOT NULL,
  "city" varchar(100),
  "country" varchar(50) DEFAULT 'PK' NOT NULL,
  "contact_email" varchar(255),
  "contact_phone" varchar(50),
  "website_url" varchar(1024),
  "logo_url" text,
  "sanctioning_body" varchar(255) DEFAULT 'WAF / IFA Affiliated',
  "status" varchar(50) DEFAULT 'APPROVED' NOT NULL,
  "is_onboarded" boolean DEFAULT false NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  CONSTRAINT "organizations_slug_unique" UNIQUE ("slug")
);
--> statement-breakpoint

ALTER TABLE "referee_certifications"
  ADD COLUMN IF NOT EXISTS "issuing_organization_id" uuid;

ALTER TABLE "referee_certifications"
  ADD COLUMN IF NOT EXISTS "athlete_id" uuid;

ALTER TABLE "referee_certifications"
  ADD COLUMN IF NOT EXISTS "issued_by_user_id" uuid;

ALTER TABLE "referee_certifications"
  ADD COLUMN IF NOT EXISTS "notes" text;

DO $$ BEGIN
  ALTER TABLE "referee_certifications"
    ADD CONSTRAINT "referee_certifications_issuing_organization_id_organizations_id_fk"
    FOREIGN KEY ("issuing_organization_id") REFERENCES "organizations"("id") ON DELETE SET NULL;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
  ALTER TABLE "referee_certifications"
    ADD CONSTRAINT "referee_certifications_issued_by_user_id_users_id_fk"
    FOREIGN KEY ("issued_by_user_id") REFERENCES "users"("id") ON DELETE SET NULL;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END $$;

CREATE INDEX IF NOT EXISTS "idx_referee_certifications_org_id"
  ON "referee_certifications" ("issuing_organization_id");

CREATE INDEX IF NOT EXISTS "idx_referee_certifications_athlete_id"
  ON "referee_certifications" ("athlete_id");

ALTER TABLE "role_applications"
  ADD COLUMN IF NOT EXISTS "target_organization_id" uuid;

ALTER TABLE "role_applications"
  ADD COLUMN IF NOT EXISTS "athlete_id" uuid;

DO $$ BEGIN
  ALTER TABLE "role_applications"
    ADD CONSTRAINT "role_applications_target_organization_id_organizations_id_fk"
    FOREIGN KEY ("target_organization_id") REFERENCES "organizations"("id") ON DELETE SET NULL;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END $$;

CREATE INDEX IF NOT EXISTS "idx_role_applications_target_org_status"
  ON "role_applications" ("target_organization_id", "status");

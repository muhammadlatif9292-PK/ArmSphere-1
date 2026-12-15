-- Migration 0035: Manual Pakistani PKR Tournament Payments (v1)
-- Adds organizer PKR receiving account config on organizations & events,
-- registration payment status tracking, and the manual_payment_submissions ledger
-- with DB-level partial unique indexes protecting duplicate references and concurrency.

ALTER TABLE "organizations"
  ADD COLUMN IF NOT EXISTS "pkr_payment_config" jsonb;
--> statement-breakpoint

ALTER TABLE "events"
  ADD COLUMN IF NOT EXISTS "entry_fee_pkr" integer,
  ADD COLUMN IF NOT EXISTS "pkr_payment_config" jsonb;
--> statement-breakpoint

ALTER TABLE "event_registrations"
  ADD COLUMN IF NOT EXISTS "payment_status" varchar(40),
  ADD COLUMN IF NOT EXISTS "payment_amount_pkr" integer,
  ADD COLUMN IF NOT EXISTS "guest_count" integer NOT NULL DEFAULT 0;
--> statement-breakpoint

CREATE TABLE IF NOT EXISTS "manual_payment_submissions" (
  "id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
  "event_id" uuid NOT NULL REFERENCES "events"("id") ON DELETE CASCADE,
  "organization_id" uuid REFERENCES "organizations"("id") ON DELETE SET NULL,
  "scope_key" varchar(80) NOT NULL,
  "registration_id" uuid NOT NULL REFERENCES "event_registrations"("id") ON DELETE CASCADE,
  "athlete_id" uuid NOT NULL REFERENCES "athlete_profiles"("id") ON DELETE CASCADE,
  "user_id" uuid NOT NULL REFERENCES "users"("id") ON DELETE CASCADE,
  "payment_method" varchar(32) NOT NULL,
  "amount_pkr" integer NOT NULL,
  "currency" varchar(10) NOT NULL DEFAULT 'PKR',
  "raw_reference" varchar(160),
  "normalized_reference" varchar(160),
  "receipt_bucket" varchar(120),
  "receipt_file_key" varchar(512),
  "receipt_mime_type" varchar(64),
  "receipt_size_bytes" integer,
  "receipt_sha256" varchar(64),
  "status" varchar(40) NOT NULL DEFAULT 'PENDING_VERIFICATION',
  "rejection_reason" text,
  "reviewed_by_user_id" uuid REFERENCES "users"("id") ON DELETE SET NULL,
  "reviewed_at" timestamp,
  "cash_collected_by_user_id" uuid REFERENCES "users"("id") ON DELETE SET NULL,
  "cash_collected_at" timestamp,
  "review_version" integer NOT NULL DEFAULT 0,
  "submitted_at" timestamp DEFAULT now() NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL
);
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_manual_payment_submissions_event_id"
  ON "manual_payment_submissions" ("event_id");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_manual_payment_submissions_registration_id"
  ON "manual_payment_submissions" ("registration_id");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_manual_payment_submissions_status"
  ON "manual_payment_submissions" ("status");
--> statement-breakpoint

-- DB-level duplicate reference & concurrency lock:
-- scope_key is 'ORG:<organization_id>' when organization_id IS NOT NULL, else 'EVENT:<event_id>',
-- eliminating PostgreSQL NULL != NULL uniqueness gaps while permitting resubmission after REJECTED.
CREATE UNIQUE INDEX IF NOT EXISTS "idx_manual_payment_submissions_active_ref_unique"
  ON "manual_payment_submissions" ("scope_key", "payment_method", "normalized_reference")
  WHERE "normalized_reference" IS NOT NULL
    AND "status" IN ('PENDING_VERIFICATION', 'VERIFIED');
--> statement-breakpoint

-- DB-level single active submission lock per registration (permits resubmission after REJECTED).
CREATE UNIQUE INDEX IF NOT EXISTS "idx_manual_payment_submissions_active_reg_unique"
  ON "manual_payment_submissions" ("registration_id")
  WHERE "status" IN ('PENDING_VERIFICATION', 'CASH_DUE_AT_VENUE', 'VERIFIED');

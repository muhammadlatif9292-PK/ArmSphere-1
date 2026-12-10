-- Pass 2: Pakistani Identity Verification (Tier 1 WhatsApp OTP + Tier 2 CNIC/Selfie + Admin Review)
-- Safe, additive migration preserving all existing user accounts and athlete profiles.
-- Existing accounts default to phone_verification_status = 'UNVERIFIED' and are never auto-merged.

ALTER TABLE "users"
  ADD COLUMN IF NOT EXISTS "phone_number_e164" varchar(20),
  ADD COLUMN IF NOT EXISTS "phone_number_hash" varchar(64),
  ADD COLUMN IF NOT EXISTS "phone_verification_status" varchar(30) NOT NULL DEFAULT 'UNVERIFIED',
  ADD COLUMN IF NOT EXISTS "phone_verified_at" timestamp;
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_users_phone_hash"
  ON "users" ("phone_number_hash");
--> statement-breakpoint

-- Enforce one verified Pakistani phone number per active account (prevents duplicate ownership
-- while allowing legitimate phone replacement / SIM reassignment once released from old account).
CREATE UNIQUE INDEX IF NOT EXISTS "idx_users_verified_phone_unique"
  ON "users" ("phone_number_hash")
  WHERE "phone_verification_status" = 'VERIFIED' AND "is_active" = true AND "phone_number_hash" IS NOT NULL;
--> statement-breakpoint

CREATE TABLE IF NOT EXISTS "phone_otp_challenges" (
  "id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid REFERENCES "users"("id"),
  "phone_e164" varchar(20) NOT NULL,
  "phone_hash" varchar(64) NOT NULL,
  "purpose" varchar(32) NOT NULL DEFAULT 'VERIFY_PHONE',
  "otp_salt" varchar(64) NOT NULL,
  "otp_hash" varchar(128) NOT NULL,
  "attempts" integer NOT NULL DEFAULT 0,
  "max_attempts" integer NOT NULL DEFAULT 5,
  "expires_at" timestamp NOT NULL,
  "consumed_at" timestamp,
  "provider_message_id" varchar(255),
  "provider_status" varchar(50) NOT NULL DEFAULT 'DISPATCHED',
  "install_id" varchar(128),
  "ip_address" varchar(64),
  "created_at" timestamp NOT NULL DEFAULT now()
);
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_phone_otp_challenges_phone_hash"
  ON "phone_otp_challenges" ("phone_hash");
--> statement-breakpoint
CREATE INDEX IF NOT EXISTS "idx_phone_otp_challenges_user_id"
  ON "phone_otp_challenges" ("user_id");
--> statement-breakpoint
CREATE INDEX IF NOT EXISTS "idx_phone_otp_challenges_expires_at"
  ON "phone_otp_challenges" ("expires_at");
--> statement-breakpoint

CREATE TABLE IF NOT EXISTS "user_device_bindings" (
  "id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL REFERENCES "users"("id"),
  "install_id" varchar(128) NOT NULL,
  "platform" varchar(32) NOT NULL DEFAULT 'unknown',
  "attestation_signal" varchar(128),
  "risk_score" integer NOT NULL DEFAULT 0,
  "last_seen_at" timestamp NOT NULL DEFAULT now(),
  "revoked_at" timestamp,
  "created_at" timestamp NOT NULL DEFAULT now()
);
--> statement-breakpoint

CREATE UNIQUE INDEX IF NOT EXISTS "idx_user_device_bindings_user_install"
  ON "user_device_bindings" ("user_id", "install_id");
--> statement-breakpoint
CREATE INDEX IF NOT EXISTS "idx_user_device_bindings_install_id"
  ON "user_device_bindings" ("install_id");
--> statement-breakpoint

ALTER TABLE "athlete_verifications"
  ADD COLUMN IF NOT EXISTS "cnic_hash" varchar(64),
  ADD COLUMN IF NOT EXISTS "cnic_last4" varchar(4),
  ADD COLUMN IF NOT EXISTS "submitted_full_name" varchar(255),
  ADD COLUMN IF NOT EXISTS "submitted_date_of_birth" timestamp,
  ADD COLUMN IF NOT EXISTS "profile_name_snapshot" varchar(255),
  ADD COLUMN IF NOT EXISTS "name_discrepancy_flag" boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS "duplicate_candidate_ids" jsonb,
  ADD COLUMN IF NOT EXISTS "cnic_document_id" uuid,
  ADD COLUMN IF NOT EXISTS "selfie_document_id" uuid,
  ADD COLUMN IF NOT EXISTS "ocr_extracted_payload" jsonb,
  ADD COLUMN IF NOT EXISTS "submitted_at" timestamp,
  ADD COLUMN IF NOT EXISTS "reviewed_at" timestamp,
  ADD COLUMN IF NOT EXISTS "resubmission_requested_fields" jsonb,
  ADD COLUMN IF NOT EXISTS "images_purged_at" timestamp,
  ADD COLUMN IF NOT EXISTS "images_purge_reason" varchar(120),
  ADD COLUMN IF NOT EXISTS "privacy_consent_at" timestamp,
  ADD COLUMN IF NOT EXISTS "privacy_policy_version" varchar(32),
  ADD COLUMN IF NOT EXISTS "review_version" integer NOT NULL DEFAULT 0;
--> statement-breakpoint

-- Enforce one active or verified CNIC hash across accounts while allowing same-account resubmission
-- after REJECTED or NEEDS_RESUBMISSION. Never enforce uniqueness on name + DOB.
CREATE UNIQUE INDEX IF NOT EXISTS "idx_athlete_verifications_active_cnic_unique"
  ON "athlete_verifications" ("cnic_hash")
  WHERE "cnic_hash" IS NOT NULL AND "status" IN ('PENDING_REVIEW', 'PENDING', 'VERIFIED');
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_athlete_verifications_submitted_dob"
  ON "athlete_verifications" ("submitted_date_of_birth");
--> statement-breakpoint

ALTER TABLE "athlete_documents"
  ADD COLUMN IF NOT EXISTS "mime_type" varchar(100),
  ADD COLUMN IF NOT EXISTS "size_bytes" integer,
  ADD COLUMN IF NOT EXISTS "retention_policy" varchar(64) NOT NULL DEFAULT 'PURGE_ON_FINAL_DECISION',
  ADD COLUMN IF NOT EXISTS "deleted_at" timestamp,
  ADD COLUMN IF NOT EXISTS "deleted_reason" varchar(120),
  ADD COLUMN IF NOT EXISTS "storage_purged_at" timestamp;
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_athlete_documents_athlete_id"
  ON "athlete_documents" ("athlete_id");
--> statement-breakpoint
CREATE INDEX IF NOT EXISTS "idx_athlete_documents_active"
  ON "athlete_documents" ("athlete_id", "is_deleted");

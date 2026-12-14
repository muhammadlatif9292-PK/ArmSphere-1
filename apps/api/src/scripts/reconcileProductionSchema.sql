-- ============================================================================
-- ArmSphere PRODUCTION SCHEMA RECONCILE (additive-only, idempotent)
-- Generated: 2026-12-14 from verified chain state (migrations 0000..0036 == drizzle schema).
-- Purpose: bring a stale production database up to the current schema WITHOUT data loss.
-- Properties:
--   * Every statement is guarded: CREATE .. IF NOT EXISTS, ADD COLUMN IF NOT EXISTS,
--     and DO-block constraint guards. Safe to run multiple times.
--   * Additive only: no DROP, no column type changes, no data deletion.
--   * NOT NULL columns without a DEFAULT are added nullable, then SET NOT NULL only if
--     the table is empty (3 columns: match_tables.event_id, community_posts.external_url,
--     community_posts.platform). On a populated table they stay nullable -- a documented,
--     intentional relaxation; application code always supplies these values on insert.
--   * Idempotent data backfills and identity triggers from migrations 0019/0023/0026/0028/0031
--     are included verbatim. Migration 0035 is NOT executed; its DDL objects are reconciled.
-- Apply: Neon SQL Editor (or psql) against the PRODUCTION database, inside one transaction.
-- ============================================================================
BEGIN;

-- ===== S1: tables =====
CREATE TABLE IF NOT EXISTS "announcements" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "title" varchar(255) NOT NULL,
  "content" text NOT NULL,
  "scope" varchar(50) NOT NULL,
  "scope_id" varchar(255),
  "created_by_id" uuid NOT NULL,
  "is_pinned" boolean DEFAULT false NOT NULL,
  "is_archived" boolean DEFAULT false NOT NULL,
  "scheduled_for" timestamp,
  "published_at" timestamp,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "athlete_biometric_history" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "athlete_id" uuid NOT NULL,
  "field_name" varchar(64) NOT NULL,
  "previous_value" real,
  "new_value" real,
  "canonical_unit" varchar(10) DEFAULT 'cm' NOT NULL,
  "source" varchar(40) DEFAULT 'SELF_REPORTED' NOT NULL,
  "verification_status" varchar(40) DEFAULT 'SELF_REPORTED' NOT NULL,
  "updated_by" uuid NOT NULL,
  "verified_by_official_id" uuid,
  "event_id" uuid,
  "idempotency_key" varchar(255),
  "created_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "athlete_biometrics" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "athlete_id" uuid NOT NULL,
  "hand_length" real,
  "hand_width" real,
  "palm_length" real,
  "arm_span" real,
  "forearm_circumference" real,
  "bicep_circumference" real,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  "canonical_unit" varchar(10) DEFAULT 'cm' NOT NULL,
  "verification_status" varchar(40) DEFAULT 'SELF_REPORTED' NOT NULL,
  "measurement_source" varchar(40) DEFAULT 'SELF_REPORTED' NOT NULL,
  "verified_by" uuid,
  "verified_at" timestamp,
  "verified_event_id" uuid,
  "version" integer DEFAULT 1 NOT NULL,
  "last_idempotency_key" varchar(255),
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "athlete_clubs" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "name" varchar(255) NOT NULL,
  "city" varchar(100) NOT NULL,
  "province" varchar(100) NOT NULL,
  "is_deleted" boolean DEFAULT false NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  "latitude" real,
  "longitude" real,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "athlete_documents" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "athlete_id" uuid NOT NULL,
  "document_type" varchar(100) NOT NULL,
  "file_key" varchar(512) NOT NULL,
  "bucket_name" varchar(100) NOT NULL,
  "sha256_hash" varchar(64) NOT NULL,
  "is_deleted" boolean DEFAULT false NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  "mime_type" varchar(100),
  "size_bytes" integer,
  "retention_policy" varchar(64) DEFAULT 'PURGE_ON_FINAL_DECISION' NOT NULL,
  "deleted_at" timestamp,
  "deleted_reason" varchar(120),
  "storage_purged_at" timestamp,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "athlete_measurements" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "athlete_id" uuid NOT NULL,
  "height" real,
  "weight" real,
  "reach" real,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "athlete_profile_history" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "athlete_id" uuid NOT NULL,
  "changed_by" uuid NOT NULL,
  "old_data" jsonb,
  "new_data" jsonb,
  "created_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "athlete_profiles" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "display_name" varchar(255) NOT NULL,
  "biography" text,
  "province" varchar(100) NOT NULL,
  "city" varchar(100) NOT NULL,
  "club_id" uuid,
  "handedness" varchar(50) NOT NULL,
  "dominant_arm" varchar(50) NOT NULL,
  "date_of_birth" timestamp NOT NULL,
  "gender" varchar(50) NOT NULL,
  "weight_class" varchar(50) NOT NULL,
  "height" real,
  "weight" real,
  "reach" real,
  "profile_photo" text,
  "left_arm_elo" integer DEFAULT 1000 NOT NULL,
  "right_arm_elo" integer DEFAULT 1000 NOT NULL,
  "left_arm_confidence" real DEFAULT 1 NOT NULL,
  "right_arm_confidence" real DEFAULT 1 NOT NULL,
  "is_deleted" boolean DEFAULT false NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  "deleted_at" timestamp,
  "profile_visibility" varchar(20) DEFAULT 'PUBLIC' NOT NULL,
  "is_searchable" boolean DEFAULT true NOT NULL,
  "stripe_customer_id" varchar(255),
  "profile_qr_code" varchar(255),
  "latitude" real,
  "longitude" real,
  "location_visibility" varchar(20) DEFAULT 'AREA' NOT NULL,
  "location_fuzz_seed" varchar(64),
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "athlete_social_links" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "athlete_id" uuid NOT NULL,
  "instagram" varchar(255),
  "youtube" varchar(255),
  "facebook" varchar(255),
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "athlete_verifications" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "athlete_id" uuid NOT NULL,
  "status" varchar(50) DEFAULT 'UNVERIFIED' NOT NULL,
  "reviewer_id" uuid,
  "rejection_reason" text,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  "cnic_hash" varchar(64),
  "cnic_last4" varchar(4),
  "submitted_full_name" varchar(255),
  "submitted_date_of_birth" timestamp,
  "profile_name_snapshot" varchar(255),
  "name_discrepancy_flag" boolean DEFAULT false NOT NULL,
  "duplicate_candidate_ids" jsonb,
  "cnic_document_id" uuid,
  "selfie_document_id" uuid,
  "ocr_extracted_payload" jsonb,
  "submitted_at" timestamp,
  "reviewed_at" timestamp,
  "resubmission_requested_fields" jsonb,
  "images_purged_at" timestamp,
  "images_purge_reason" varchar(120),
  "privacy_consent_at" timestamp,
  "privacy_policy_version" varchar(32),
  "review_version" integer DEFAULT 0 NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "audit_events" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "event_id" uuid NOT NULL,
  "parent_hash" varchar(64) NOT NULL,
  "event_hash" varchar(64) NOT NULL,
  "actor_id" uuid,
  "entity_type" varchar(100) NOT NULL,
  "entity_id" uuid NOT NULL,
  "action" varchar(255) NOT NULL,
  "payload" jsonb,
  "created_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "audit_logs" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid,
  "action" varchar(255) NOT NULL,
  "details" jsonb,
  "ip_address" varchar(45),
  "user_agent" text,
  "created_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "auth_tokens" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "token_hash" text NOT NULL,
  "token_type" varchar(50) NOT NULL,
  "expires_at" timestamp NOT NULL,
  "used_at" timestamp,
  "created_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "belt_lineage" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "title_id" uuid NOT NULL,
  "athlete_id" uuid NOT NULL,
  "acquired_at" timestamp NOT NULL,
  "vacated_at" timestamp,
  "reason" varchar(255) NOT NULL,
  "defenses_count" integer DEFAULT 0 NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "blocked_users" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "blocker_id" uuid NOT NULL,
  "blocked_id" uuid NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "bracket_seeds" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "bracket_id" uuid NOT NULL,
  "athlete_id" uuid NOT NULL,
  "seed_position" integer NOT NULL,
  "is_manual_override" boolean DEFAULT false NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "brackets" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "event_id" uuid NOT NULL,
  "name" varchar(255) NOT NULL,
  "format" varchar(50) NOT NULL,
  "division" varchar(50) NOT NULL,
  "weight_class" varchar(50) NOT NULL,
  "arm" varchar(10) NOT NULL,
  "status" varchar(50) DEFAULT 'DRAFT' NOT NULL,
  "seeding_locked" boolean DEFAULT false NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "championship_challenges" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "title_id" uuid NOT NULL,
  "challenger_id" uuid NOT NULL,
  "status" varchar(50) DEFAULT 'PENDING' NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "championship_titles" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "name" varchar(255) NOT NULL,
  "arm" varchar(5) NOT NULL,
  "division" varchar(50) NOT NULL,
  "weight_class" varchar(50) NOT NULL,
  "active_champion_id" uuid,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "community_posts" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "athlete_id" uuid NOT NULL,
  "media_type" varchar(50) NOT NULL,
  "file_key" varchar(512) NOT NULL,
  "bucket_name" varchar(255) NOT NULL,
  "caption" text,
  "match_id" uuid,
  "is_deleted" boolean DEFAULT false NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  "external_url" varchar(1024) NOT NULL,
  "platform" varchar(50) NOT NULL,
  "category" varchar(50),
  "moderation_status" varchar(50) DEFAULT 'PENDING' NOT NULL,
  "moderated_by" uuid,
  "moderated_at" timestamp,
  "exercise_type" varchar(50),
  "weight_kg" numeric(10,2),
  "reps" integer,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "conversation_participants" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "conversation_id" uuid NOT NULL,
  "user_id" uuid NOT NULL,
  "joined_at" timestamp DEFAULT now() NOT NULL,
  "last_read_at" timestamp,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "conversations" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "type" varchar(50) DEFAULT 'DIRECT' NOT NULL,
  "metadata" jsonb,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "dispute_comments" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "dispute_id" uuid NOT NULL,
  "author_id" uuid NOT NULL,
  "comment" text NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "dispute_evidence" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "dispute_id" uuid NOT NULL,
  "submitter_id" uuid NOT NULL,
  "file_url" text NOT NULL,
  "file_type" varchar(50) NOT NULL,
  "sha256_hash" varchar(64) NOT NULL,
  "virus_scanned" boolean DEFAULT false NOT NULL,
  "virus_scan_result" varchar(50) DEFAULT 'PENDING' NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "disputes" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "match_id" uuid,
  "creator_id" uuid NOT NULL,
  "title" varchar(255) NOT NULL,
  "description" text NOT NULL,
  "status" varchar(50) DEFAULT 'OPEN' NOT NULL,
  "resolution_details" text,
  "assigned_reviewer_id" uuid,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  "province" varchar(100),
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "elo_ledger" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "match_id" uuid NOT NULL,
  "athlete_id" uuid NOT NULL,
  "arm" varchar(5) NOT NULL,
  "previous_elo" integer NOT NULL,
  "new_elo" integer NOT NULL,
  "elo_delta" integer NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "event_registrations" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "event_id" uuid NOT NULL,
  "athlete_id" uuid NOT NULL,
  "division" varchar(50) NOT NULL,
  "weight_class" varchar(50) NOT NULL,
  "arm" varchar(10) NOT NULL,
  "status" varchar(50) DEFAULT 'PENDING' NOT NULL,
  "notes" text,
  "approved_by" uuid,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  "payment_confirmed_by_organizer" boolean DEFAULT false NOT NULL,
  "payment_confirmed_at" timestamp,
  "profile_qr_code" varchar(255),
  "athlete_full_name" varchar(255),
  "checked_in_at" timestamp,
  "checked_in_by" uuid,
  "payment_status" varchar(40),
  "payment_amount_pkr" integer,
  "guest_count" integer DEFAULT 0 NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "events" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "name" varchar(255) NOT NULL,
  "start_date" timestamp NOT NULL,
  "end_date" timestamp NOT NULL,
  "registration_start" timestamp NOT NULL,
  "registration_end" timestamp NOT NULL,
  "province" varchar(100) NOT NULL,
  "city" varchar(100) NOT NULL,
  "venue" varchar(255) NOT NULL,
  "capacity" integer NOT NULL,
  "status" varchar(50) DEFAULT 'DRAFT' NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  "registration_fee_cents" integer,
  "payment_qr_image_url" varchar(1024),
  "organizer_id" uuid,
  "payment_method" varchar(50) DEFAULT 'STRIPE' NOT NULL,
  "step1_config" jsonb,
  "schedule_milestones" jsonb,
  "entry_fee_pkr" integer,
  "pkr_payment_config" jsonb,
  "organization_id" uuid,
  "latitude" real,
  "longitude" real,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "follows" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "follower_id" uuid NOT NULL,
  "following_id" uuid NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "informal_event_participants" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "informal_event_id" uuid NOT NULL,
  "user_id" uuid NOT NULL,
  "joined_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "informal_events" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "created_by_user_id" uuid NOT NULL,
  "title" varchar(255) NOT NULL,
  "description" text NOT NULL,
  "city" varchar(100) NOT NULL,
  "province" varchar(100),
  "scheduled_at" timestamp NOT NULL,
  "max_participants" integer,
  "is_public" boolean DEFAULT true NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  "latitude" real,
  "longitude" real,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "manual_payment_submissions" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "event_id" uuid NOT NULL,
  "organization_id" uuid,
  "scope_key" varchar(80) NOT NULL,
  "registration_id" uuid NOT NULL,
  "athlete_id" uuid NOT NULL,
  "user_id" uuid NOT NULL,
  "payment_method" varchar(32) NOT NULL,
  "amount_pkr" integer NOT NULL,
  "currency" varchar(10) DEFAULT 'PKR' NOT NULL,
  "raw_reference" varchar(160),
  "normalized_reference" varchar(160),
  "receipt_bucket" varchar(120),
  "receipt_file_key" varchar(512),
  "receipt_mime_type" varchar(64),
  "receipt_size_bytes" integer,
  "receipt_sha256" varchar(64),
  "status" varchar(40) DEFAULT 'PENDING_VERIFICATION' NOT NULL,
  "rejection_reason" text,
  "reviewed_by_user_id" uuid,
  "reviewed_at" timestamp,
  "cash_collected_by_user_id" uuid,
  "cash_collected_at" timestamp,
  "review_version" integer DEFAULT 0 NOT NULL,
  "submitted_at" timestamp DEFAULT now() NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "match_tables" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "name" varchar(100) NOT NULL,
  "status" varchar(50) DEFAULT 'IDLE' NOT NULL,
  "current_match_id" uuid,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  "event_id" uuid NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "matches" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "challenger_id" uuid NOT NULL,
  "opponent_id" uuid NOT NULL,
  "arm" varchar(5) NOT NULL,
  "referee_id" uuid NOT NULL,
  "winner_id" uuid NOT NULL,
  "score_line" varchar(10) NOT NULL,
  "status" varchar(50) DEFAULT 'DRAFT' NOT NULL,
  "evidence_url" varchar(1024),
  "created_at" timestamp DEFAULT now() NOT NULL,
  "verified_at" timestamp,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  "idempotency_key" varchar(255),
  "province" varchar(100),
  "match_context" varchar(32) DEFAULT 'STANDALONE' NOT NULL,
  "tournament_id" uuid,
  "division_key" varchar(120),
  "round_number" integer,
  "tournament_bout_id" varchar(120),
  "team_challenge_bout_id" varchar(120),
  "pair_fingerprint" varchar(160),
  "athlete_a_elo_before" integer,
  "athlete_a_elo_after" integer,
  "athlete_a_elo_delta" integer,
  "athlete_b_elo_before" integer,
  "athlete_b_elo_after" integer,
  "athlete_b_elo_delta" integer,
  "overrides_match_id" uuid,
  "superseded_by_match_id" uuid,
  "override_reason" text,
  "overridden_at" timestamp,
  "overridden_by_user_id" uuid,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "messages" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "conversation_id" uuid NOT NULL,
  "sender_id" uuid NOT NULL,
  "content" text NOT NULL,
  "attachments" jsonb,
  "is_edited" boolean DEFAULT false NOT NULL,
  "is_deleted" boolean DEFAULT false NOT NULL,
  "sequence" integer DEFAULT 1 NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "notifications" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "title" varchar(255) NOT NULL,
  "content" text NOT NULL,
  "priority" varchar(20) DEFAULT 'LOW' NOT NULL,
  "category" varchar(50) NOT NULL,
  "status" varchar(20) DEFAULT 'UNREAD' NOT NULL,
  "group_id" varchar(100),
  "expires_at" timestamp,
  "metadata" jsonb,
  "delivery_receipts" jsonb,
  "retry_count" integer DEFAULT 0 NOT NULL,
  "max_retries" integer DEFAULT 3 NOT NULL,
  "last_attempt_at" timestamp,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "official_certificates" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "certificate_type" varchar(50) NOT NULL,
  "status" varchar(50) DEFAULT 'BLOCKED' NOT NULL,
  "event_id" uuid,
  "recipient_user_id" uuid,
  "issuer_user_id" uuid NOT NULL,
  "certificate_number" varchar(100),
  "file_key" varchar(1024),
  "sha256_hash" varchar(64),
  "metadata" jsonb,
  "blocked_reason" text,
  "idempotency_key" varchar(255) NOT NULL,
  "issued_at" timestamp,
  "expires_at" timestamp,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "official_weighins" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "registration_id" uuid NOT NULL,
  "attempt_number" integer NOT NULL,
  "weight" real NOT NULL,
  "status" varchar(50) NOT NULL,
  "certified_by" uuid NOT NULL,
  "is_locked" boolean DEFAULT false NOT NULL,
  "reassigned_division" varchar(50),
  "reassigned_weight_class" varchar(50),
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  "unit" varchar(10) DEFAULT 'kg' NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "organizations" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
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
  "pkr_payment_config" jsonb,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "payments" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "event_registration_id" uuid NOT NULL,
  "amount_cents" integer NOT NULL,
  "currency" varchar(10) DEFAULT 'CAD' NOT NULL,
  "stripe_payment_intent_id" varchar(255) NOT NULL,
  "status" varchar(50) DEFAULT 'PENDING' NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "pending_actions" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "idempotency_key" varchar(255) NOT NULL,
  "action_type" varchar(100) NOT NULL,
  "payload" jsonb NOT NULL,
  "status" varchar(50) DEFAULT 'PENDING' NOT NULL,
  "error_reason" text,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "phone_otp_challenges" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid,
  "phone_e164" varchar(20) NOT NULL,
  "phone_hash" varchar(64) NOT NULL,
  "purpose" varchar(32) DEFAULT 'VERIFY_PHONE' NOT NULL,
  "otp_salt" varchar(64) NOT NULL,
  "otp_hash" varchar(128) NOT NULL,
  "attempts" integer DEFAULT 0 NOT NULL,
  "max_attempts" integer DEFAULT 5 NOT NULL,
  "expires_at" timestamp NOT NULL,
  "consumed_at" timestamp,
  "provider_message_id" varchar(255),
  "provider_status" varchar(50) DEFAULT 'DISPATCHED' NOT NULL,
  "install_id" varchar(128),
  "ip_address" varchar(64),
  "created_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "post_comments" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "post_id" uuid NOT NULL,
  "athlete_id" uuid NOT NULL,
  "body" text NOT NULL,
  "is_deleted" boolean DEFAULT false NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "post_likes" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "post_id" uuid NOT NULL,
  "athlete_id" uuid NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "prestige_metrics" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "athlete_id" uuid NOT NULL,
  "prestige_score" real DEFAULT 0 NOT NULL,
  "pfp_rank" integer DEFAULT 0 NOT NULL,
  "dominance_metric" real DEFAULT 0 NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "processed_stripe_events" (
  "id" varchar(255) NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "radar_beacons" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "beacon_type" varchar(30) NOT NULL,
  "title" varchar(255) NOT NULL,
  "latitude" real NOT NULL,
  "longitude" real NOT NULL,
  "weight_class" varchar(50),
  "arm_preference" varchar(20),
  "expires_at" timestamp NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "ranking_snapshots" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "athlete_id" uuid NOT NULL,
  "snapshot_type" varchar(50) NOT NULL,
  "arm" varchar(5) NOT NULL,
  "division" varchar(50) NOT NULL,
  "weight_class" varchar(50) NOT NULL,
  "elo_rating" integer NOT NULL,
  "rank" integer NOT NULL,
  "previous_rank" integer,
  "rank_movement" varchar(20) DEFAULT 'UNCHANGED' NOT NULL,
  "snapshot_date" timestamp NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "referee_certifications" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "certification_level" varchar(100) NOT NULL,
  "issued_at" timestamp NOT NULL,
  "expires_at" timestamp,
  "issuing_body" varchar(255) NOT NULL,
  "status" varchar(50) DEFAULT 'ACTIVE' NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  "issuing_organization_id" uuid,
  "athlete_id" uuid,
  "issued_by_user_id" uuid,
  "notes" text,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "role_applications" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "role" varchar(50) NOT NULL,
  "status" varchar(50) DEFAULT 'PENDING' NOT NULL,
  "experience_details" text,
  "certification_number" varchar(100),
  "documents" jsonb,
  "reviewer_id" uuid,
  "reviewed_at" timestamp,
  "review_notes" text,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  "target_organization_id" uuid,
  "athlete_id" uuid,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "sanctions" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "type" varchar(50) NOT NULL,
  "reason" text NOT NULL,
  "issued_by_id" uuid NOT NULL,
  "starts_at" timestamp NOT NULL,
  "ends_at" timestamp,
  "status" varchar(50) DEFAULT 'ACTIVE' NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  "province" varchar(100),
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "scheduled_jobs" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "job_type" text NOT NULL,
  "payload" jsonb,
  "status" text DEFAULT 'pending' NOT NULL,
  "scheduled_for" timestamp NOT NULL,
  "last_run_at" timestamp,
  "last_error" text,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "sparring_invites" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "sender_team_id" uuid NOT NULL,
  "recipient_team_id" uuid NOT NULL,
  "creator_id" uuid NOT NULL,
  "responder_id" uuid,
  "status" varchar(50) DEFAULT 'PENDING' NOT NULL,
  "scheduled_date" timestamp,
  "location" varchar(255),
  "message" text,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  "responded_at" timestamp,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "support_ticket_messages" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "ticket_id" uuid NOT NULL,
  "sender_id" uuid NOT NULL,
  "message" text NOT NULL,
  "is_internal" boolean DEFAULT false NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "support_tickets" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "assigned_agent_id" uuid,
  "category" varchar(50) DEFAULT 'GENERAL' NOT NULL,
  "priority" varchar(20) DEFAULT 'NORMAL' NOT NULL,
  "subject" varchar(255) NOT NULL,
  "description" text NOT NULL,
  "status" varchar(30) DEFAULT 'OPEN' NOT NULL,
  "resolution_notes" text,
  "resolved_at" timestamp,
  "resolved_by_id" uuid,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "sync_tombstones" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "table_name" varchar(100) NOT NULL,
  "record_id" uuid NOT NULL,
  "owner_user_id" uuid,
  "deleted_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "talent_nominations" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "nominated_by_user_id" uuid NOT NULL,
  "nominee_name" varchar(255) NOT NULL,
  "nominee_contact" varchar(255),
  "city" varchar(100) NOT NULL,
  "province" varchar(100) NOT NULL,
  "notes" text,
  "status" varchar(50) DEFAULT 'PENDING' NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "team_challenge_bouts" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "challenge_id" uuid NOT NULL,
  "bout_order" integer DEFAULT 1 NOT NULL,
  "arm" varchar(10) NOT NULL,
  "weight_category" varchar(60) DEFAULT 'Open' NOT NULL,
  "challenger_athlete_id" uuid NOT NULL,
  "opponent_athlete_id" uuid,
  "challenger_readiness" varchar(20) DEFAULT 'PENDING' NOT NULL,
  "opponent_readiness" varchar(20) DEFAULT 'PENDING' NOT NULL,
  "status" varchar(30) DEFAULT 'NOMINATED' NOT NULL,
  "challenger_qr_verified" boolean DEFAULT false NOT NULL,
  "opponent_qr_verified" boolean DEFAULT false NOT NULL,
  "winner_side" varchar(20),
  "winner_athlete_id" uuid,
  "score_challenger" integer,
  "score_opponent" integer,
  "match_id" uuid,
  "created_at" timestamp DEFAULT NOW() NOT NULL,
  "updated_at" timestamp DEFAULT NOW() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "team_challenges" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "challenger_team_id" uuid NOT NULL,
  "opponent_team_id" uuid NOT NULL,
  "mode" varchar(30) DEFAULT 'FRIENDLY' NOT NULL,
  "status" varchar(40) DEFAULT 'PENDING_MIRROR' NOT NULL,
  "created_by_user_id" uuid NOT NULL,
  "referee_user_id" uuid,
  "referee_status" varchar(30) DEFAULT 'NONE' NOT NULL,
  "proposed_scheduled_at" timestamp,
  "proposed_venue" varchar(255),
  "proposed_city" varchar(120),
  "schedule_proposed_by_team_id" uuid,
  "schedule_confirmed_by_challenger" boolean DEFAULT false NOT NULL,
  "schedule_confirmed_by_opponent" boolean DEFAULT false NOT NULL,
  "counter_proposed_by_team_id" uuid,
  "scorecard_submitted_by_team_id" uuid,
  "challenger_score" integer DEFAULT 0 NOT NULL,
  "opponent_score" integer DEFAULT 0 NOT NULL,
  "winner_team_id" uuid,
  "notes" text,
  "completed_at" timestamp,
  "created_at" timestamp DEFAULT NOW() NOT NULL,
  "updated_at" timestamp DEFAULT NOW() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "team_members" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "team_id" uuid NOT NULL,
  "athlete_id" uuid NOT NULL,
  "role" varchar(50) DEFAULT 'MEMBER' NOT NULL,
  "joined_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "teams" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "name" varchar(255) NOT NULL,
  "description" text,
  "founded_at" timestamp,
  "club_id" uuid,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  "city" varchar(120),
  "region" varchar(120),
  "wins" integer DEFAULT 0 NOT NULL,
  "losses" integer DEFAULT 0 NOT NULL,
  "draws" integer DEFAULT 0 NOT NULL,
  "club_war_wins" integer DEFAULT 0 NOT NULL,
  "club_war_losses" integer DEFAULT 0 NOT NULL,
  "club_war_draws" integer DEFAULT 0 NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "ticket_types" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "event_id" uuid NOT NULL,
  "name" varchar(255) NOT NULL,
  "price_cents" integer NOT NULL,
  "quantity_available" integer NOT NULL,
  "quantity_sold" integer DEFAULT 0 NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "tickets" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "ticket_type_id" uuid NOT NULL,
  "purchaser_user_id" uuid NOT NULL,
  "stripe_payment_intent_id" varchar(255),
  "status" varchar(50) DEFAULT 'PENDING' NOT NULL,
  "purchased_at" timestamp DEFAULT now() NOT NULL,
  "confirmation_code" varchar(255) NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "tournament_matches" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "bracket_id" uuid NOT NULL,
  "round" integer NOT NULL,
  "match_index" integer NOT NULL,
  "bracket_type" varchar(50) DEFAULT 'PRIMARY' NOT NULL,
  "athlete_a_id" uuid,
  "athlete_b_id" uuid,
  "winner_id" uuid,
  "score_line" varchar(50),
  "status" varchar(50) DEFAULT 'PENDING' NOT NULL,
  "table_id" uuid,
  "referee_id" uuid,
  "next_match_id" uuid,
  "next_match_player_position" varchar(1),
  "losers_next_match_id" uuid,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  "province" varchar(100),
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "tournament_table_queue" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "table_id" uuid NOT NULL,
  "match_id" uuid NOT NULL,
  "position" integer NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "user_communication_preferences" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "push_enabled" boolean DEFAULT true NOT NULL,
  "email_enabled" boolean DEFAULT true NOT NULL,
  "sms_enabled" boolean DEFAULT true NOT NULL,
  "quiet_hours_enabled" boolean DEFAULT false NOT NULL,
  "quiet_hours_start" varchar(5),
  "quiet_hours_end" varchar(5),
  "quiet_hours_timezone" varchar(50),
  "categories_config" jsonb,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "user_device_bindings" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "install_id" varchar(128) NOT NULL,
  "platform" varchar(32) DEFAULT 'unknown' NOT NULL,
  "attestation_signal" varchar(128),
  "risk_score" integer DEFAULT 0 NOT NULL,
  "last_seen_at" timestamp DEFAULT now() NOT NULL,
  "revoked_at" timestamp,
  "created_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "user_device_tokens" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "token" varchar(255) NOT NULL,
  "device_type" varchar(50) NOT NULL,
  "last_used_at" timestamp DEFAULT now() NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "user_devices" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "device_id" varchar(255) NOT NULL,
  "platform" varchar(50) NOT NULL,
  "fcm_token" varchar(512),
  "apns_token" varchar(512),
  "app_version" varchar(50),
  "locale" varchar(50),
  "timezone" varchar(100),
  "push_enabled" boolean DEFAULT true NOT NULL,
  "last_active_at" timestamp DEFAULT now() NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "user_role_grants" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "role" varchar(50) NOT NULL,
  "status" varchar(50) DEFAULT 'ACTIVE' NOT NULL,
  "scope" varchar(100),
  "granted_by" uuid,
  "granted_at" timestamp DEFAULT now() NOT NULL,
  "revoked_at" timestamp,
  "revocation_reason" text,
  "verification_metadata" jsonb,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "user_sessions" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "token_family" uuid NOT NULL,
  "refresh_token_hash" text NOT NULL,
  "is_revoked" boolean DEFAULT false NOT NULL,
  "expires_at" timestamp NOT NULL,
  "ip_address" varchar(45),
  "user_agent" text,
  "created_at" timestamp DEFAULT now() NOT NULL,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "users" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "email" varchar(255) NOT NULL,
  "username" varchar(100) NOT NULL,
  "password_hash" text NOT NULL,
  "role" varchar(50) DEFAULT 'ATHLETE' NOT NULL,
  "full_name" varchar(255) NOT NULL,
  "is_active" boolean DEFAULT true NOT NULL,
  "mfa_secret" text,
  "mfa_enabled" boolean DEFAULT false NOT NULL,
  "mfa_recovery_codes" text,
  "google_id" varchar(255),
  "apple_id" varchar(255),
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  "regional_coverage" varchar(100),
  "province" varchar(100),
  "profile_qr_code" varchar(255),
  "phone_number_e164" varchar(20),
  "phone_number_hash" varchar(64),
  "phone_verification_status" varchar(30) DEFAULT 'UNVERIFIED' NOT NULL,
  "phone_verified_at" timestamp,
  PRIMARY KEY ("id")
);
CREATE TABLE IF NOT EXISTS "venue_partners" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "name" varchar(255) NOT NULL,
  "city" varchar(100) NOT NULL,
  "province" varchar(100) NOT NULL,
  "address" text NOT NULL,
  "contact_info" varchar(255),
  "description" text,
  "logo_url" varchar(1024),
  "owner_user_id" uuid,
  "is_verified" boolean DEFAULT false NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  "updated_at" timestamp DEFAULT now() NOT NULL,
  "latitude" real,
  "longitude" real,
  PRIMARY KEY ("id")
);

-- ===== S2: columns (verbatim from migration chain, guarded) =====
ALTER TABLE "athlete_biometrics" ADD COLUMN IF NOT EXISTS "canonical_unit" varchar(10) NOT NULL DEFAULT 'cm';
ALTER TABLE "athlete_biometrics" ADD COLUMN IF NOT EXISTS "verification_status" varchar(40) NOT NULL DEFAULT 'SELF_REPORTED';
ALTER TABLE "athlete_biometrics" ADD COLUMN IF NOT EXISTS "measurement_source" varchar(40) NOT NULL DEFAULT 'SELF_REPORTED';
ALTER TABLE "athlete_biometrics" ADD COLUMN IF NOT EXISTS "verified_by" uuid REFERENCES "users"("id");
ALTER TABLE "athlete_biometrics" ADD COLUMN IF NOT EXISTS "verified_at" timestamp;
ALTER TABLE "athlete_biometrics" ADD COLUMN IF NOT EXISTS "verified_event_id" uuid;
ALTER TABLE "athlete_biometrics" ADD COLUMN IF NOT EXISTS "version" integer NOT NULL DEFAULT 1;
ALTER TABLE "athlete_biometrics" ADD COLUMN IF NOT EXISTS "last_idempotency_key" varchar(255);
ALTER TABLE "athlete_clubs" ADD COLUMN IF NOT EXISTS "latitude" real;
ALTER TABLE "athlete_clubs" ADD COLUMN IF NOT EXISTS "longitude" real;
ALTER TABLE "athlete_documents" ADD COLUMN IF NOT EXISTS "mime_type" varchar(100);
ALTER TABLE "athlete_documents" ADD COLUMN IF NOT EXISTS "size_bytes" integer;
ALTER TABLE "athlete_documents" ADD COLUMN IF NOT EXISTS "retention_policy" varchar(64) NOT NULL DEFAULT 'PURGE_ON_FINAL_DECISION';
ALTER TABLE "athlete_documents" ADD COLUMN IF NOT EXISTS "deleted_at" timestamp;
ALTER TABLE "athlete_documents" ADD COLUMN IF NOT EXISTS "deleted_reason" varchar(120);
ALTER TABLE "athlete_documents" ADD COLUMN IF NOT EXISTS "storage_purged_at" timestamp;
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "profile_visibility" varchar(20) DEFAULT 'PUBLIC' NOT NULL;
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "is_searchable" boolean DEFAULT true NOT NULL;
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "stripe_customer_id" varchar(255);
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS profile_qr_code VARCHAR(255);
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "latitude" real;
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "longitude" real;
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "location_visibility" varchar(20) DEFAULT 'AREA' NOT NULL;
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "location_fuzz_seed" varchar(64);
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "cnic_hash" varchar(64);
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "cnic_last4" varchar(4);
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "submitted_full_name" varchar(255);
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "submitted_date_of_birth" timestamp;
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "profile_name_snapshot" varchar(255);
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "name_discrepancy_flag" boolean NOT NULL DEFAULT false;
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "duplicate_candidate_ids" jsonb;
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "cnic_document_id" uuid;
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "selfie_document_id" uuid;
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "ocr_extracted_payload" jsonb;
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "submitted_at" timestamp;
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "reviewed_at" timestamp;
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "resubmission_requested_fields" jsonb;
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "images_purged_at" timestamp;
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "images_purge_reason" varchar(120);
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "privacy_consent_at" timestamp;
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "privacy_policy_version" varchar(32);
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "review_version" integer NOT NULL DEFAULT 0;
ALTER TABLE "community_posts" ADD COLUMN IF NOT EXISTS "external_url" varchar(1024);
ALTER TABLE "community_posts" ADD COLUMN IF NOT EXISTS "platform" varchar(50);
ALTER TABLE "community_posts" ADD COLUMN IF NOT EXISTS "category" varchar(50);
ALTER TABLE "community_posts" ADD COLUMN IF NOT EXISTS "moderation_status" varchar(50) DEFAULT 'PENDING' NOT NULL;
ALTER TABLE "community_posts" ADD COLUMN IF NOT EXISTS "moderated_by" uuid;
ALTER TABLE "community_posts" ADD COLUMN IF NOT EXISTS "moderated_at" timestamp;
ALTER TABLE "community_posts" ADD COLUMN IF NOT EXISTS "exercise_type" varchar(50);
ALTER TABLE "community_posts" ADD COLUMN IF NOT EXISTS "weight_kg" numeric(10, 2);
ALTER TABLE "community_posts" ADD COLUMN IF NOT EXISTS "reps" integer;
ALTER TABLE "disputes" ADD COLUMN IF NOT EXISTS "province" varchar(100);
ALTER TABLE "event_registrations" ADD COLUMN IF NOT EXISTS "payment_confirmed_by_organizer" boolean DEFAULT false NOT NULL;
ALTER TABLE "event_registrations" ADD COLUMN IF NOT EXISTS "payment_confirmed_at" timestamp;
ALTER TABLE "event_registrations" ADD COLUMN IF NOT EXISTS profile_qr_code VARCHAR(255);
ALTER TABLE "event_registrations" ADD COLUMN IF NOT EXISTS athlete_full_name VARCHAR(255);
ALTER TABLE "event_registrations" ADD COLUMN IF NOT EXISTS checked_in_at TIMESTAMP;
ALTER TABLE "event_registrations" ADD COLUMN IF NOT EXISTS checked_in_by UUID REFERENCES users(id);
ALTER TABLE "event_registrations" ADD COLUMN IF NOT EXISTS "payment_status" varchar(40);
ALTER TABLE "event_registrations" ADD COLUMN IF NOT EXISTS "payment_amount_pkr" integer;
ALTER TABLE "event_registrations" ADD COLUMN IF NOT EXISTS "guest_count" integer NOT NULL DEFAULT 0;
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS "registration_fee_cents" integer;
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS "payment_qr_image_url" varchar(1024);
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS "organizer_id" uuid;
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS "payment_method" varchar(50) DEFAULT 'STRIPE' NOT NULL;
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS step1_config JSONB;
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS schedule_milestones JSONB;
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS "entry_fee_pkr" integer;
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS "pkr_payment_config" jsonb;
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS "organization_id" uuid;
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS "latitude" real;
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS "longitude" real;
ALTER TABLE "informal_events" ADD COLUMN IF NOT EXISTS "latitude" real;
ALTER TABLE "informal_events" ADD COLUMN IF NOT EXISTS "longitude" real;
ALTER TABLE "match_tables" ADD COLUMN IF NOT EXISTS "event_id" uuid;
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "idempotency_key" varchar(255);
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "province" varchar(100);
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
ALTER TABLE "official_weighins" ADD COLUMN IF NOT EXISTS "unit" varchar(10) NOT NULL DEFAULT 'kg';
ALTER TABLE "organizations" ADD COLUMN IF NOT EXISTS "pkr_payment_config" jsonb;
ALTER TABLE "referee_certifications" ADD COLUMN IF NOT EXISTS "issuing_organization_id" uuid;
ALTER TABLE "referee_certifications" ADD COLUMN IF NOT EXISTS "athlete_id" uuid;
ALTER TABLE "referee_certifications" ADD COLUMN IF NOT EXISTS "issued_by_user_id" uuid;
ALTER TABLE "referee_certifications" ADD COLUMN IF NOT EXISTS "notes" text;
ALTER TABLE "role_applications" ADD COLUMN IF NOT EXISTS "target_organization_id" uuid;
ALTER TABLE "role_applications" ADD COLUMN IF NOT EXISTS "athlete_id" uuid;
ALTER TABLE "sanctions" ADD COLUMN IF NOT EXISTS "province" varchar(100);
ALTER TABLE "teams" ADD COLUMN IF NOT EXISTS "city" varchar(120);
ALTER TABLE "teams" ADD COLUMN IF NOT EXISTS "region" varchar(120);
ALTER TABLE "teams" ADD COLUMN IF NOT EXISTS "wins" INTEGER NOT NULL DEFAULT 0;
ALTER TABLE "teams" ADD COLUMN IF NOT EXISTS "losses" INTEGER NOT NULL DEFAULT 0;
ALTER TABLE "teams" ADD COLUMN IF NOT EXISTS "draws" INTEGER NOT NULL DEFAULT 0;
ALTER TABLE "teams" ADD COLUMN IF NOT EXISTS "club_war_wins" INTEGER NOT NULL DEFAULT 0;
ALTER TABLE "teams" ADD COLUMN IF NOT EXISTS "club_war_losses" INTEGER NOT NULL DEFAULT 0;
ALTER TABLE "teams" ADD COLUMN IF NOT EXISTS "club_war_draws" INTEGER NOT NULL DEFAULT 0;
ALTER TABLE "tournament_matches" ADD COLUMN IF NOT EXISTS "province" varchar(100);
ALTER TABLE "users" ADD COLUMN IF NOT EXISTS "regional_coverage" varchar(100);
ALTER TABLE "users" ADD COLUMN IF NOT EXISTS "province" varchar(100);
ALTER TABLE "users" ADD COLUMN IF NOT EXISTS profile_qr_code VARCHAR(255);
ALTER TABLE "users" ADD COLUMN IF NOT EXISTS "phone_number_e164" varchar(20);
ALTER TABLE "users" ADD COLUMN IF NOT EXISTS "phone_number_hash" varchar(64);
ALTER TABLE "users" ADD COLUMN IF NOT EXISTS "phone_verification_status" varchar(30) NOT NULL DEFAULT 'UNVERIFIED';
ALTER TABLE "users" ADD COLUMN IF NOT EXISTS "phone_verified_at" timestamp;
ALTER TABLE "venue_partners" ADD COLUMN IF NOT EXISTS "latitude" real;
ALTER TABLE "venue_partners" ADD COLUMN IF NOT EXISTS "longitude" real;

-- ===== S2b: remaining columns (state-derived, guarded) =====
ALTER TABLE "announcements" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "announcements" ADD COLUMN IF NOT EXISTS "title" varchar(255);
ALTER TABLE "announcements" ADD COLUMN IF NOT EXISTS "content" text;
ALTER TABLE "announcements" ADD COLUMN IF NOT EXISTS "scope" varchar(50);
ALTER TABLE "announcements" ADD COLUMN IF NOT EXISTS "scope_id" varchar(255);
ALTER TABLE "announcements" ADD COLUMN IF NOT EXISTS "created_by_id" uuid;
ALTER TABLE "announcements" ADD COLUMN IF NOT EXISTS "is_pinned" boolean DEFAULT false NOT NULL;
ALTER TABLE "announcements" ADD COLUMN IF NOT EXISTS "is_archived" boolean DEFAULT false NOT NULL;
ALTER TABLE "announcements" ADD COLUMN IF NOT EXISTS "scheduled_for" timestamp;
ALTER TABLE "announcements" ADD COLUMN IF NOT EXISTS "published_at" timestamp;
ALTER TABLE "announcements" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "announcements" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "athlete_biometric_history" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "athlete_biometric_history" ADD COLUMN IF NOT EXISTS "athlete_id" uuid;
ALTER TABLE "athlete_biometric_history" ADD COLUMN IF NOT EXISTS "field_name" varchar(64);
ALTER TABLE "athlete_biometric_history" ADD COLUMN IF NOT EXISTS "previous_value" real;
ALTER TABLE "athlete_biometric_history" ADD COLUMN IF NOT EXISTS "new_value" real;
ALTER TABLE "athlete_biometric_history" ADD COLUMN IF NOT EXISTS "canonical_unit" varchar(10) DEFAULT 'cm' NOT NULL;
ALTER TABLE "athlete_biometric_history" ADD COLUMN IF NOT EXISTS "source" varchar(40) DEFAULT 'SELF_REPORTED' NOT NULL;
ALTER TABLE "athlete_biometric_history" ADD COLUMN IF NOT EXISTS "verification_status" varchar(40) DEFAULT 'SELF_REPORTED' NOT NULL;
ALTER TABLE "athlete_biometric_history" ADD COLUMN IF NOT EXISTS "updated_by" uuid;
ALTER TABLE "athlete_biometric_history" ADD COLUMN IF NOT EXISTS "verified_by_official_id" uuid;
ALTER TABLE "athlete_biometric_history" ADD COLUMN IF NOT EXISTS "event_id" uuid;
ALTER TABLE "athlete_biometric_history" ADD COLUMN IF NOT EXISTS "idempotency_key" varchar(255);
ALTER TABLE "athlete_biometric_history" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "athlete_biometrics" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "athlete_biometrics" ADD COLUMN IF NOT EXISTS "athlete_id" uuid;
ALTER TABLE "athlete_biometrics" ADD COLUMN IF NOT EXISTS "hand_length" real;
ALTER TABLE "athlete_biometrics" ADD COLUMN IF NOT EXISTS "hand_width" real;
ALTER TABLE "athlete_biometrics" ADD COLUMN IF NOT EXISTS "palm_length" real;
ALTER TABLE "athlete_biometrics" ADD COLUMN IF NOT EXISTS "arm_span" real;
ALTER TABLE "athlete_biometrics" ADD COLUMN IF NOT EXISTS "forearm_circumference" real;
ALTER TABLE "athlete_biometrics" ADD COLUMN IF NOT EXISTS "bicep_circumference" real;
ALTER TABLE "athlete_biometrics" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "athlete_biometrics" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "athlete_clubs" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "athlete_clubs" ADD COLUMN IF NOT EXISTS "name" varchar(255);
ALTER TABLE "athlete_clubs" ADD COLUMN IF NOT EXISTS "city" varchar(100);
ALTER TABLE "athlete_clubs" ADD COLUMN IF NOT EXISTS "province" varchar(100);
ALTER TABLE "athlete_clubs" ADD COLUMN IF NOT EXISTS "is_deleted" boolean DEFAULT false NOT NULL;
ALTER TABLE "athlete_clubs" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "athlete_clubs" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "athlete_documents" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "athlete_documents" ADD COLUMN IF NOT EXISTS "athlete_id" uuid;
ALTER TABLE "athlete_documents" ADD COLUMN IF NOT EXISTS "document_type" varchar(100);
ALTER TABLE "athlete_documents" ADD COLUMN IF NOT EXISTS "file_key" varchar(512);
ALTER TABLE "athlete_documents" ADD COLUMN IF NOT EXISTS "bucket_name" varchar(100);
ALTER TABLE "athlete_documents" ADD COLUMN IF NOT EXISTS "sha256_hash" varchar(64);
ALTER TABLE "athlete_documents" ADD COLUMN IF NOT EXISTS "is_deleted" boolean DEFAULT false NOT NULL;
ALTER TABLE "athlete_documents" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "athlete_documents" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "athlete_measurements" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "athlete_measurements" ADD COLUMN IF NOT EXISTS "athlete_id" uuid;
ALTER TABLE "athlete_measurements" ADD COLUMN IF NOT EXISTS "height" real;
ALTER TABLE "athlete_measurements" ADD COLUMN IF NOT EXISTS "weight" real;
ALTER TABLE "athlete_measurements" ADD COLUMN IF NOT EXISTS "reach" real;
ALTER TABLE "athlete_measurements" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "athlete_measurements" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "athlete_profile_history" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "athlete_profile_history" ADD COLUMN IF NOT EXISTS "athlete_id" uuid;
ALTER TABLE "athlete_profile_history" ADD COLUMN IF NOT EXISTS "changed_by" uuid;
ALTER TABLE "athlete_profile_history" ADD COLUMN IF NOT EXISTS "old_data" jsonb;
ALTER TABLE "athlete_profile_history" ADD COLUMN IF NOT EXISTS "new_data" jsonb;
ALTER TABLE "athlete_profile_history" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "user_id" uuid;
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "display_name" varchar(255);
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "biography" text;
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "province" varchar(100);
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "city" varchar(100);
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "club_id" uuid;
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "handedness" varchar(50);
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "dominant_arm" varchar(50);
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "date_of_birth" timestamp;
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "gender" varchar(50);
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "weight_class" varchar(50);
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "height" real;
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "weight" real;
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "reach" real;
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "profile_photo" text;
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "left_arm_elo" integer DEFAULT 1000 NOT NULL;
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "right_arm_elo" integer DEFAULT 1000 NOT NULL;
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "left_arm_confidence" real DEFAULT 1 NOT NULL;
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "right_arm_confidence" real DEFAULT 1 NOT NULL;
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "is_deleted" boolean DEFAULT false NOT NULL;
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "athlete_profiles" ADD COLUMN IF NOT EXISTS "deleted_at" timestamp;
ALTER TABLE "athlete_social_links" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "athlete_social_links" ADD COLUMN IF NOT EXISTS "athlete_id" uuid;
ALTER TABLE "athlete_social_links" ADD COLUMN IF NOT EXISTS "instagram" varchar(255);
ALTER TABLE "athlete_social_links" ADD COLUMN IF NOT EXISTS "youtube" varchar(255);
ALTER TABLE "athlete_social_links" ADD COLUMN IF NOT EXISTS "facebook" varchar(255);
ALTER TABLE "athlete_social_links" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "athlete_social_links" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "athlete_id" uuid;
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "status" varchar(50) DEFAULT 'UNVERIFIED' NOT NULL;
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "reviewer_id" uuid;
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "rejection_reason" text;
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "athlete_verifications" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "audit_events" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "audit_events" ADD COLUMN IF NOT EXISTS "event_id" uuid;
ALTER TABLE "audit_events" ADD COLUMN IF NOT EXISTS "parent_hash" varchar(64);
ALTER TABLE "audit_events" ADD COLUMN IF NOT EXISTS "event_hash" varchar(64);
ALTER TABLE "audit_events" ADD COLUMN IF NOT EXISTS "actor_id" uuid;
ALTER TABLE "audit_events" ADD COLUMN IF NOT EXISTS "entity_type" varchar(100);
ALTER TABLE "audit_events" ADD COLUMN IF NOT EXISTS "entity_id" uuid;
ALTER TABLE "audit_events" ADD COLUMN IF NOT EXISTS "action" varchar(255);
ALTER TABLE "audit_events" ADD COLUMN IF NOT EXISTS "payload" jsonb;
ALTER TABLE "audit_events" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "audit_logs" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "audit_logs" ADD COLUMN IF NOT EXISTS "user_id" uuid;
ALTER TABLE "audit_logs" ADD COLUMN IF NOT EXISTS "action" varchar(255);
ALTER TABLE "audit_logs" ADD COLUMN IF NOT EXISTS "details" jsonb;
ALTER TABLE "audit_logs" ADD COLUMN IF NOT EXISTS "ip_address" varchar(45);
ALTER TABLE "audit_logs" ADD COLUMN IF NOT EXISTS "user_agent" text;
ALTER TABLE "audit_logs" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "auth_tokens" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "auth_tokens" ADD COLUMN IF NOT EXISTS "user_id" uuid;
ALTER TABLE "auth_tokens" ADD COLUMN IF NOT EXISTS "token_hash" text;
ALTER TABLE "auth_tokens" ADD COLUMN IF NOT EXISTS "token_type" varchar(50);
ALTER TABLE "auth_tokens" ADD COLUMN IF NOT EXISTS "expires_at" timestamp;
ALTER TABLE "auth_tokens" ADD COLUMN IF NOT EXISTS "used_at" timestamp;
ALTER TABLE "auth_tokens" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "belt_lineage" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "belt_lineage" ADD COLUMN IF NOT EXISTS "title_id" uuid;
ALTER TABLE "belt_lineage" ADD COLUMN IF NOT EXISTS "athlete_id" uuid;
ALTER TABLE "belt_lineage" ADD COLUMN IF NOT EXISTS "acquired_at" timestamp;
ALTER TABLE "belt_lineage" ADD COLUMN IF NOT EXISTS "vacated_at" timestamp;
ALTER TABLE "belt_lineage" ADD COLUMN IF NOT EXISTS "reason" varchar(255);
ALTER TABLE "belt_lineage" ADD COLUMN IF NOT EXISTS "defenses_count" integer DEFAULT 0 NOT NULL;
ALTER TABLE "belt_lineage" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "belt_lineage" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "blocked_users" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "blocked_users" ADD COLUMN IF NOT EXISTS "blocker_id" uuid;
ALTER TABLE "blocked_users" ADD COLUMN IF NOT EXISTS "blocked_id" uuid;
ALTER TABLE "blocked_users" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "bracket_seeds" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "bracket_seeds" ADD COLUMN IF NOT EXISTS "bracket_id" uuid;
ALTER TABLE "bracket_seeds" ADD COLUMN IF NOT EXISTS "athlete_id" uuid;
ALTER TABLE "bracket_seeds" ADD COLUMN IF NOT EXISTS "seed_position" integer;
ALTER TABLE "bracket_seeds" ADD COLUMN IF NOT EXISTS "is_manual_override" boolean DEFAULT false NOT NULL;
ALTER TABLE "bracket_seeds" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "bracket_seeds" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "brackets" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "brackets" ADD COLUMN IF NOT EXISTS "event_id" uuid;
ALTER TABLE "brackets" ADD COLUMN IF NOT EXISTS "name" varchar(255);
ALTER TABLE "brackets" ADD COLUMN IF NOT EXISTS "format" varchar(50);
ALTER TABLE "brackets" ADD COLUMN IF NOT EXISTS "division" varchar(50);
ALTER TABLE "brackets" ADD COLUMN IF NOT EXISTS "weight_class" varchar(50);
ALTER TABLE "brackets" ADD COLUMN IF NOT EXISTS "arm" varchar(10);
ALTER TABLE "brackets" ADD COLUMN IF NOT EXISTS "status" varchar(50) DEFAULT 'DRAFT' NOT NULL;
ALTER TABLE "brackets" ADD COLUMN IF NOT EXISTS "seeding_locked" boolean DEFAULT false NOT NULL;
ALTER TABLE "brackets" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "brackets" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "championship_challenges" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "championship_challenges" ADD COLUMN IF NOT EXISTS "title_id" uuid;
ALTER TABLE "championship_challenges" ADD COLUMN IF NOT EXISTS "challenger_id" uuid;
ALTER TABLE "championship_challenges" ADD COLUMN IF NOT EXISTS "status" varchar(50) DEFAULT 'PENDING' NOT NULL;
ALTER TABLE "championship_challenges" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "championship_challenges" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "championship_titles" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "championship_titles" ADD COLUMN IF NOT EXISTS "name" varchar(255);
ALTER TABLE "championship_titles" ADD COLUMN IF NOT EXISTS "arm" varchar(5);
ALTER TABLE "championship_titles" ADD COLUMN IF NOT EXISTS "division" varchar(50);
ALTER TABLE "championship_titles" ADD COLUMN IF NOT EXISTS "weight_class" varchar(50);
ALTER TABLE "championship_titles" ADD COLUMN IF NOT EXISTS "active_champion_id" uuid;
ALTER TABLE "championship_titles" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "championship_titles" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "community_posts" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "community_posts" ADD COLUMN IF NOT EXISTS "athlete_id" uuid;
ALTER TABLE "community_posts" ADD COLUMN IF NOT EXISTS "media_type" varchar(50);
ALTER TABLE "community_posts" ADD COLUMN IF NOT EXISTS "file_key" varchar(512);
ALTER TABLE "community_posts" ADD COLUMN IF NOT EXISTS "bucket_name" varchar(255);
ALTER TABLE "community_posts" ADD COLUMN IF NOT EXISTS "caption" text;
ALTER TABLE "community_posts" ADD COLUMN IF NOT EXISTS "match_id" uuid;
ALTER TABLE "community_posts" ADD COLUMN IF NOT EXISTS "is_deleted" boolean DEFAULT false NOT NULL;
ALTER TABLE "community_posts" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "community_posts" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "conversation_participants" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "conversation_participants" ADD COLUMN IF NOT EXISTS "conversation_id" uuid;
ALTER TABLE "conversation_participants" ADD COLUMN IF NOT EXISTS "user_id" uuid;
ALTER TABLE "conversation_participants" ADD COLUMN IF NOT EXISTS "joined_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "conversation_participants" ADD COLUMN IF NOT EXISTS "last_read_at" timestamp;
ALTER TABLE "conversations" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "conversations" ADD COLUMN IF NOT EXISTS "type" varchar(50) DEFAULT 'DIRECT' NOT NULL;
ALTER TABLE "conversations" ADD COLUMN IF NOT EXISTS "metadata" jsonb;
ALTER TABLE "conversations" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "conversations" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "dispute_comments" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "dispute_comments" ADD COLUMN IF NOT EXISTS "dispute_id" uuid;
ALTER TABLE "dispute_comments" ADD COLUMN IF NOT EXISTS "author_id" uuid;
ALTER TABLE "dispute_comments" ADD COLUMN IF NOT EXISTS "comment" text;
ALTER TABLE "dispute_comments" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "dispute_evidence" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "dispute_evidence" ADD COLUMN IF NOT EXISTS "dispute_id" uuid;
ALTER TABLE "dispute_evidence" ADD COLUMN IF NOT EXISTS "submitter_id" uuid;
ALTER TABLE "dispute_evidence" ADD COLUMN IF NOT EXISTS "file_url" text;
ALTER TABLE "dispute_evidence" ADD COLUMN IF NOT EXISTS "file_type" varchar(50);
ALTER TABLE "dispute_evidence" ADD COLUMN IF NOT EXISTS "sha256_hash" varchar(64);
ALTER TABLE "dispute_evidence" ADD COLUMN IF NOT EXISTS "virus_scanned" boolean DEFAULT false NOT NULL;
ALTER TABLE "dispute_evidence" ADD COLUMN IF NOT EXISTS "virus_scan_result" varchar(50) DEFAULT 'PENDING' NOT NULL;
ALTER TABLE "dispute_evidence" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "disputes" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "disputes" ADD COLUMN IF NOT EXISTS "match_id" uuid;
ALTER TABLE "disputes" ADD COLUMN IF NOT EXISTS "creator_id" uuid;
ALTER TABLE "disputes" ADD COLUMN IF NOT EXISTS "title" varchar(255);
ALTER TABLE "disputes" ADD COLUMN IF NOT EXISTS "description" text;
ALTER TABLE "disputes" ADD COLUMN IF NOT EXISTS "status" varchar(50) DEFAULT 'OPEN' NOT NULL;
ALTER TABLE "disputes" ADD COLUMN IF NOT EXISTS "resolution_details" text;
ALTER TABLE "disputes" ADD COLUMN IF NOT EXISTS "assigned_reviewer_id" uuid;
ALTER TABLE "disputes" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "disputes" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "elo_ledger" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "elo_ledger" ADD COLUMN IF NOT EXISTS "match_id" uuid;
ALTER TABLE "elo_ledger" ADD COLUMN IF NOT EXISTS "athlete_id" uuid;
ALTER TABLE "elo_ledger" ADD COLUMN IF NOT EXISTS "arm" varchar(5);
ALTER TABLE "elo_ledger" ADD COLUMN IF NOT EXISTS "previous_elo" integer;
ALTER TABLE "elo_ledger" ADD COLUMN IF NOT EXISTS "new_elo" integer;
ALTER TABLE "elo_ledger" ADD COLUMN IF NOT EXISTS "elo_delta" integer;
ALTER TABLE "elo_ledger" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "event_registrations" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "event_registrations" ADD COLUMN IF NOT EXISTS "event_id" uuid;
ALTER TABLE "event_registrations" ADD COLUMN IF NOT EXISTS "athlete_id" uuid;
ALTER TABLE "event_registrations" ADD COLUMN IF NOT EXISTS "division" varchar(50);
ALTER TABLE "event_registrations" ADD COLUMN IF NOT EXISTS "weight_class" varchar(50);
ALTER TABLE "event_registrations" ADD COLUMN IF NOT EXISTS "arm" varchar(10);
ALTER TABLE "event_registrations" ADD COLUMN IF NOT EXISTS "status" varchar(50) DEFAULT 'PENDING' NOT NULL;
ALTER TABLE "event_registrations" ADD COLUMN IF NOT EXISTS "notes" text;
ALTER TABLE "event_registrations" ADD COLUMN IF NOT EXISTS "approved_by" uuid;
ALTER TABLE "event_registrations" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "event_registrations" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS "name" varchar(255);
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS "start_date" timestamp;
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS "end_date" timestamp;
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS "registration_start" timestamp;
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS "registration_end" timestamp;
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS "province" varchar(100);
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS "city" varchar(100);
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS "venue" varchar(255);
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS "capacity" integer;
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS "status" varchar(50) DEFAULT 'DRAFT' NOT NULL;
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "events" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "follows" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "follows" ADD COLUMN IF NOT EXISTS "follower_id" uuid;
ALTER TABLE "follows" ADD COLUMN IF NOT EXISTS "following_id" uuid;
ALTER TABLE "follows" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "informal_event_participants" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "informal_event_participants" ADD COLUMN IF NOT EXISTS "informal_event_id" uuid;
ALTER TABLE "informal_event_participants" ADD COLUMN IF NOT EXISTS "user_id" uuid;
ALTER TABLE "informal_event_participants" ADD COLUMN IF NOT EXISTS "joined_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "informal_events" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "informal_events" ADD COLUMN IF NOT EXISTS "created_by_user_id" uuid;
ALTER TABLE "informal_events" ADD COLUMN IF NOT EXISTS "title" varchar(255);
ALTER TABLE "informal_events" ADD COLUMN IF NOT EXISTS "description" text;
ALTER TABLE "informal_events" ADD COLUMN IF NOT EXISTS "city" varchar(100);
ALTER TABLE "informal_events" ADD COLUMN IF NOT EXISTS "province" varchar(100);
ALTER TABLE "informal_events" ADD COLUMN IF NOT EXISTS "scheduled_at" timestamp;
ALTER TABLE "informal_events" ADD COLUMN IF NOT EXISTS "max_participants" integer;
ALTER TABLE "informal_events" ADD COLUMN IF NOT EXISTS "is_public" boolean DEFAULT true NOT NULL;
ALTER TABLE "informal_events" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "informal_events" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "event_id" uuid;
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "organization_id" uuid;
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "scope_key" varchar(80);
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "registration_id" uuid;
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "athlete_id" uuid;
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "user_id" uuid;
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "payment_method" varchar(32);
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "amount_pkr" integer;
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "currency" varchar(10) DEFAULT 'PKR' NOT NULL;
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "raw_reference" varchar(160);
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "normalized_reference" varchar(160);
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "receipt_bucket" varchar(120);
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "receipt_file_key" varchar(512);
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "receipt_mime_type" varchar(64);
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "receipt_size_bytes" integer;
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "receipt_sha256" varchar(64);
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "status" varchar(40) DEFAULT 'PENDING_VERIFICATION' NOT NULL;
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "rejection_reason" text;
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "reviewed_by_user_id" uuid;
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "reviewed_at" timestamp;
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "cash_collected_by_user_id" uuid;
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "cash_collected_at" timestamp;
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "review_version" integer DEFAULT 0 NOT NULL;
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "submitted_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "manual_payment_submissions" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "match_tables" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "match_tables" ADD COLUMN IF NOT EXISTS "name" varchar(100);
ALTER TABLE "match_tables" ADD COLUMN IF NOT EXISTS "status" varchar(50) DEFAULT 'IDLE' NOT NULL;
ALTER TABLE "match_tables" ADD COLUMN IF NOT EXISTS "current_match_id" uuid;
ALTER TABLE "match_tables" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "match_tables" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "challenger_id" uuid;
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "opponent_id" uuid;
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "arm" varchar(5);
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "referee_id" uuid;
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "winner_id" uuid;
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "score_line" varchar(10);
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "status" varchar(50) DEFAULT 'DRAFT' NOT NULL;
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "evidence_url" varchar(1024);
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "matches" ADD COLUMN IF NOT EXISTS "verified_at" timestamp;
ALTER TABLE "messages" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "messages" ADD COLUMN IF NOT EXISTS "conversation_id" uuid;
ALTER TABLE "messages" ADD COLUMN IF NOT EXISTS "sender_id" uuid;
ALTER TABLE "messages" ADD COLUMN IF NOT EXISTS "content" text;
ALTER TABLE "messages" ADD COLUMN IF NOT EXISTS "attachments" jsonb;
ALTER TABLE "messages" ADD COLUMN IF NOT EXISTS "is_edited" boolean DEFAULT false NOT NULL;
ALTER TABLE "messages" ADD COLUMN IF NOT EXISTS "is_deleted" boolean DEFAULT false NOT NULL;
ALTER TABLE "messages" ADD COLUMN IF NOT EXISTS "sequence" integer DEFAULT 1 NOT NULL;
ALTER TABLE "messages" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "messages" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "notifications" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "notifications" ADD COLUMN IF NOT EXISTS "user_id" uuid;
ALTER TABLE "notifications" ADD COLUMN IF NOT EXISTS "title" varchar(255);
ALTER TABLE "notifications" ADD COLUMN IF NOT EXISTS "content" text;
ALTER TABLE "notifications" ADD COLUMN IF NOT EXISTS "priority" varchar(20) DEFAULT 'LOW' NOT NULL;
ALTER TABLE "notifications" ADD COLUMN IF NOT EXISTS "category" varchar(50);
ALTER TABLE "notifications" ADD COLUMN IF NOT EXISTS "status" varchar(20) DEFAULT 'UNREAD' NOT NULL;
ALTER TABLE "notifications" ADD COLUMN IF NOT EXISTS "group_id" varchar(100);
ALTER TABLE "notifications" ADD COLUMN IF NOT EXISTS "expires_at" timestamp;
ALTER TABLE "notifications" ADD COLUMN IF NOT EXISTS "metadata" jsonb;
ALTER TABLE "notifications" ADD COLUMN IF NOT EXISTS "delivery_receipts" jsonb;
ALTER TABLE "notifications" ADD COLUMN IF NOT EXISTS "retry_count" integer DEFAULT 0 NOT NULL;
ALTER TABLE "notifications" ADD COLUMN IF NOT EXISTS "max_retries" integer DEFAULT 3 NOT NULL;
ALTER TABLE "notifications" ADD COLUMN IF NOT EXISTS "last_attempt_at" timestamp;
ALTER TABLE "notifications" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "notifications" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "official_certificates" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "official_certificates" ADD COLUMN IF NOT EXISTS "certificate_type" varchar(50);
ALTER TABLE "official_certificates" ADD COLUMN IF NOT EXISTS "status" varchar(50) DEFAULT 'BLOCKED' NOT NULL;
ALTER TABLE "official_certificates" ADD COLUMN IF NOT EXISTS "event_id" uuid;
ALTER TABLE "official_certificates" ADD COLUMN IF NOT EXISTS "recipient_user_id" uuid;
ALTER TABLE "official_certificates" ADD COLUMN IF NOT EXISTS "issuer_user_id" uuid;
ALTER TABLE "official_certificates" ADD COLUMN IF NOT EXISTS "certificate_number" varchar(100);
ALTER TABLE "official_certificates" ADD COLUMN IF NOT EXISTS "file_key" varchar(1024);
ALTER TABLE "official_certificates" ADD COLUMN IF NOT EXISTS "sha256_hash" varchar(64);
ALTER TABLE "official_certificates" ADD COLUMN IF NOT EXISTS "metadata" jsonb;
ALTER TABLE "official_certificates" ADD COLUMN IF NOT EXISTS "blocked_reason" text;
ALTER TABLE "official_certificates" ADD COLUMN IF NOT EXISTS "idempotency_key" varchar(255);
ALTER TABLE "official_certificates" ADD COLUMN IF NOT EXISTS "issued_at" timestamp;
ALTER TABLE "official_certificates" ADD COLUMN IF NOT EXISTS "expires_at" timestamp;
ALTER TABLE "official_certificates" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "official_certificates" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "official_weighins" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "official_weighins" ADD COLUMN IF NOT EXISTS "registration_id" uuid;
ALTER TABLE "official_weighins" ADD COLUMN IF NOT EXISTS "attempt_number" integer;
ALTER TABLE "official_weighins" ADD COLUMN IF NOT EXISTS "weight" real;
ALTER TABLE "official_weighins" ADD COLUMN IF NOT EXISTS "status" varchar(50);
ALTER TABLE "official_weighins" ADD COLUMN IF NOT EXISTS "certified_by" uuid;
ALTER TABLE "official_weighins" ADD COLUMN IF NOT EXISTS "is_locked" boolean DEFAULT false NOT NULL;
ALTER TABLE "official_weighins" ADD COLUMN IF NOT EXISTS "reassigned_division" varchar(50);
ALTER TABLE "official_weighins" ADD COLUMN IF NOT EXISTS "reassigned_weight_class" varchar(50);
ALTER TABLE "official_weighins" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "official_weighins" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "organizations" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "organizations" ADD COLUMN IF NOT EXISTS "name" varchar(255);
ALTER TABLE "organizations" ADD COLUMN IF NOT EXISTS "slug" varchar(255);
ALTER TABLE "organizations" ADD COLUMN IF NOT EXISTS "access_code_hash" text;
ALTER TABLE "organizations" ADD COLUMN IF NOT EXISTS "president_name" varchar(255);
ALTER TABLE "organizations" ADD COLUMN IF NOT EXISTS "foundation_date" timestamp;
ALTER TABLE "organizations" ADD COLUMN IF NOT EXISTS "province" varchar(100);
ALTER TABLE "organizations" ADD COLUMN IF NOT EXISTS "city" varchar(100);
ALTER TABLE "organizations" ADD COLUMN IF NOT EXISTS "country" varchar(50) DEFAULT 'PK' NOT NULL;
ALTER TABLE "organizations" ADD COLUMN IF NOT EXISTS "contact_email" varchar(255);
ALTER TABLE "organizations" ADD COLUMN IF NOT EXISTS "contact_phone" varchar(50);
ALTER TABLE "organizations" ADD COLUMN IF NOT EXISTS "website_url" varchar(1024);
ALTER TABLE "organizations" ADD COLUMN IF NOT EXISTS "logo_url" text;
ALTER TABLE "organizations" ADD COLUMN IF NOT EXISTS "sanctioning_body" varchar(255) DEFAULT 'WAF / IFA Affiliated';
ALTER TABLE "organizations" ADD COLUMN IF NOT EXISTS "status" varchar(50) DEFAULT 'APPROVED' NOT NULL;
ALTER TABLE "organizations" ADD COLUMN IF NOT EXISTS "is_onboarded" boolean DEFAULT false NOT NULL;
ALTER TABLE "organizations" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "organizations" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "payments" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "payments" ADD COLUMN IF NOT EXISTS "event_registration_id" uuid;
ALTER TABLE "payments" ADD COLUMN IF NOT EXISTS "amount_cents" integer;
ALTER TABLE "payments" ADD COLUMN IF NOT EXISTS "currency" varchar(10) DEFAULT 'CAD' NOT NULL;
ALTER TABLE "payments" ADD COLUMN IF NOT EXISTS "stripe_payment_intent_id" varchar(255);
ALTER TABLE "payments" ADD COLUMN IF NOT EXISTS "status" varchar(50) DEFAULT 'PENDING' NOT NULL;
ALTER TABLE "payments" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "payments" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "pending_actions" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "pending_actions" ADD COLUMN IF NOT EXISTS "user_id" uuid;
ALTER TABLE "pending_actions" ADD COLUMN IF NOT EXISTS "idempotency_key" varchar(255);
ALTER TABLE "pending_actions" ADD COLUMN IF NOT EXISTS "action_type" varchar(100);
ALTER TABLE "pending_actions" ADD COLUMN IF NOT EXISTS "payload" jsonb;
ALTER TABLE "pending_actions" ADD COLUMN IF NOT EXISTS "status" varchar(50) DEFAULT 'PENDING' NOT NULL;
ALTER TABLE "pending_actions" ADD COLUMN IF NOT EXISTS "error_reason" text;
ALTER TABLE "pending_actions" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "pending_actions" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "phone_otp_challenges" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "phone_otp_challenges" ADD COLUMN IF NOT EXISTS "user_id" uuid;
ALTER TABLE "phone_otp_challenges" ADD COLUMN IF NOT EXISTS "phone_e164" varchar(20);
ALTER TABLE "phone_otp_challenges" ADD COLUMN IF NOT EXISTS "phone_hash" varchar(64);
ALTER TABLE "phone_otp_challenges" ADD COLUMN IF NOT EXISTS "purpose" varchar(32) DEFAULT 'VERIFY_PHONE' NOT NULL;
ALTER TABLE "phone_otp_challenges" ADD COLUMN IF NOT EXISTS "otp_salt" varchar(64);
ALTER TABLE "phone_otp_challenges" ADD COLUMN IF NOT EXISTS "otp_hash" varchar(128);
ALTER TABLE "phone_otp_challenges" ADD COLUMN IF NOT EXISTS "attempts" integer DEFAULT 0 NOT NULL;
ALTER TABLE "phone_otp_challenges" ADD COLUMN IF NOT EXISTS "max_attempts" integer DEFAULT 5 NOT NULL;
ALTER TABLE "phone_otp_challenges" ADD COLUMN IF NOT EXISTS "expires_at" timestamp;
ALTER TABLE "phone_otp_challenges" ADD COLUMN IF NOT EXISTS "consumed_at" timestamp;
ALTER TABLE "phone_otp_challenges" ADD COLUMN IF NOT EXISTS "provider_message_id" varchar(255);
ALTER TABLE "phone_otp_challenges" ADD COLUMN IF NOT EXISTS "provider_status" varchar(50) DEFAULT 'DISPATCHED' NOT NULL;
ALTER TABLE "phone_otp_challenges" ADD COLUMN IF NOT EXISTS "install_id" varchar(128);
ALTER TABLE "phone_otp_challenges" ADD COLUMN IF NOT EXISTS "ip_address" varchar(64);
ALTER TABLE "phone_otp_challenges" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "post_comments" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "post_comments" ADD COLUMN IF NOT EXISTS "post_id" uuid;
ALTER TABLE "post_comments" ADD COLUMN IF NOT EXISTS "athlete_id" uuid;
ALTER TABLE "post_comments" ADD COLUMN IF NOT EXISTS "body" text;
ALTER TABLE "post_comments" ADD COLUMN IF NOT EXISTS "is_deleted" boolean DEFAULT false NOT NULL;
ALTER TABLE "post_comments" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "post_likes" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "post_likes" ADD COLUMN IF NOT EXISTS "post_id" uuid;
ALTER TABLE "post_likes" ADD COLUMN IF NOT EXISTS "athlete_id" uuid;
ALTER TABLE "post_likes" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "prestige_metrics" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "prestige_metrics" ADD COLUMN IF NOT EXISTS "athlete_id" uuid;
ALTER TABLE "prestige_metrics" ADD COLUMN IF NOT EXISTS "prestige_score" real DEFAULT 0 NOT NULL;
ALTER TABLE "prestige_metrics" ADD COLUMN IF NOT EXISTS "pfp_rank" integer DEFAULT 0 NOT NULL;
ALTER TABLE "prestige_metrics" ADD COLUMN IF NOT EXISTS "dominance_metric" real DEFAULT 0 NOT NULL;
ALTER TABLE "prestige_metrics" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "prestige_metrics" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "processed_stripe_events" ADD COLUMN IF NOT EXISTS "id" varchar(255);
ALTER TABLE "processed_stripe_events" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "radar_beacons" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "radar_beacons" ADD COLUMN IF NOT EXISTS "user_id" uuid;
ALTER TABLE "radar_beacons" ADD COLUMN IF NOT EXISTS "beacon_type" varchar(30);
ALTER TABLE "radar_beacons" ADD COLUMN IF NOT EXISTS "title" varchar(255);
ALTER TABLE "radar_beacons" ADD COLUMN IF NOT EXISTS "latitude" real;
ALTER TABLE "radar_beacons" ADD COLUMN IF NOT EXISTS "longitude" real;
ALTER TABLE "radar_beacons" ADD COLUMN IF NOT EXISTS "weight_class" varchar(50);
ALTER TABLE "radar_beacons" ADD COLUMN IF NOT EXISTS "arm_preference" varchar(20);
ALTER TABLE "radar_beacons" ADD COLUMN IF NOT EXISTS "expires_at" timestamp;
ALTER TABLE "radar_beacons" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "ranking_snapshots" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "ranking_snapshots" ADD COLUMN IF NOT EXISTS "athlete_id" uuid;
ALTER TABLE "ranking_snapshots" ADD COLUMN IF NOT EXISTS "snapshot_type" varchar(50);
ALTER TABLE "ranking_snapshots" ADD COLUMN IF NOT EXISTS "arm" varchar(5);
ALTER TABLE "ranking_snapshots" ADD COLUMN IF NOT EXISTS "division" varchar(50);
ALTER TABLE "ranking_snapshots" ADD COLUMN IF NOT EXISTS "weight_class" varchar(50);
ALTER TABLE "ranking_snapshots" ADD COLUMN IF NOT EXISTS "elo_rating" integer;
ALTER TABLE "ranking_snapshots" ADD COLUMN IF NOT EXISTS "rank" integer;
ALTER TABLE "ranking_snapshots" ADD COLUMN IF NOT EXISTS "previous_rank" integer;
ALTER TABLE "ranking_snapshots" ADD COLUMN IF NOT EXISTS "rank_movement" varchar(20) DEFAULT 'UNCHANGED' NOT NULL;
ALTER TABLE "ranking_snapshots" ADD COLUMN IF NOT EXISTS "snapshot_date" timestamp;
ALTER TABLE "ranking_snapshots" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "referee_certifications" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "referee_certifications" ADD COLUMN IF NOT EXISTS "user_id" uuid;
ALTER TABLE "referee_certifications" ADD COLUMN IF NOT EXISTS "certification_level" varchar(100);
ALTER TABLE "referee_certifications" ADD COLUMN IF NOT EXISTS "issued_at" timestamp;
ALTER TABLE "referee_certifications" ADD COLUMN IF NOT EXISTS "expires_at" timestamp;
ALTER TABLE "referee_certifications" ADD COLUMN IF NOT EXISTS "issuing_body" varchar(255);
ALTER TABLE "referee_certifications" ADD COLUMN IF NOT EXISTS "status" varchar(50) DEFAULT 'ACTIVE' NOT NULL;
ALTER TABLE "referee_certifications" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "referee_certifications" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "role_applications" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "role_applications" ADD COLUMN IF NOT EXISTS "user_id" uuid;
ALTER TABLE "role_applications" ADD COLUMN IF NOT EXISTS "role" varchar(50);
ALTER TABLE "role_applications" ADD COLUMN IF NOT EXISTS "status" varchar(50) DEFAULT 'PENDING' NOT NULL;
ALTER TABLE "role_applications" ADD COLUMN IF NOT EXISTS "experience_details" text;
ALTER TABLE "role_applications" ADD COLUMN IF NOT EXISTS "certification_number" varchar(100);
ALTER TABLE "role_applications" ADD COLUMN IF NOT EXISTS "documents" jsonb;
ALTER TABLE "role_applications" ADD COLUMN IF NOT EXISTS "reviewer_id" uuid;
ALTER TABLE "role_applications" ADD COLUMN IF NOT EXISTS "reviewed_at" timestamp;
ALTER TABLE "role_applications" ADD COLUMN IF NOT EXISTS "review_notes" text;
ALTER TABLE "role_applications" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "role_applications" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "sanctions" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "sanctions" ADD COLUMN IF NOT EXISTS "user_id" uuid;
ALTER TABLE "sanctions" ADD COLUMN IF NOT EXISTS "type" varchar(50);
ALTER TABLE "sanctions" ADD COLUMN IF NOT EXISTS "reason" text;
ALTER TABLE "sanctions" ADD COLUMN IF NOT EXISTS "issued_by_id" uuid;
ALTER TABLE "sanctions" ADD COLUMN IF NOT EXISTS "starts_at" timestamp;
ALTER TABLE "sanctions" ADD COLUMN IF NOT EXISTS "ends_at" timestamp;
ALTER TABLE "sanctions" ADD COLUMN IF NOT EXISTS "status" varchar(50) DEFAULT 'ACTIVE' NOT NULL;
ALTER TABLE "sanctions" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "sanctions" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "scheduled_jobs" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "scheduled_jobs" ADD COLUMN IF NOT EXISTS "job_type" text;
ALTER TABLE "scheduled_jobs" ADD COLUMN IF NOT EXISTS "payload" jsonb;
ALTER TABLE "scheduled_jobs" ADD COLUMN IF NOT EXISTS "status" text DEFAULT 'pending' NOT NULL;
ALTER TABLE "scheduled_jobs" ADD COLUMN IF NOT EXISTS "scheduled_for" timestamp;
ALTER TABLE "scheduled_jobs" ADD COLUMN IF NOT EXISTS "last_run_at" timestamp;
ALTER TABLE "scheduled_jobs" ADD COLUMN IF NOT EXISTS "last_error" text;
ALTER TABLE "scheduled_jobs" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "scheduled_jobs" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "sparring_invites" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "sparring_invites" ADD COLUMN IF NOT EXISTS "sender_team_id" uuid;
ALTER TABLE "sparring_invites" ADD COLUMN IF NOT EXISTS "recipient_team_id" uuid;
ALTER TABLE "sparring_invites" ADD COLUMN IF NOT EXISTS "creator_id" uuid;
ALTER TABLE "sparring_invites" ADD COLUMN IF NOT EXISTS "responder_id" uuid;
ALTER TABLE "sparring_invites" ADD COLUMN IF NOT EXISTS "status" varchar(50) DEFAULT 'PENDING' NOT NULL;
ALTER TABLE "sparring_invites" ADD COLUMN IF NOT EXISTS "scheduled_date" timestamp;
ALTER TABLE "sparring_invites" ADD COLUMN IF NOT EXISTS "location" varchar(255);
ALTER TABLE "sparring_invites" ADD COLUMN IF NOT EXISTS "message" text;
ALTER TABLE "sparring_invites" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "sparring_invites" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "sparring_invites" ADD COLUMN IF NOT EXISTS "responded_at" timestamp;
ALTER TABLE "support_ticket_messages" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "support_ticket_messages" ADD COLUMN IF NOT EXISTS "ticket_id" uuid;
ALTER TABLE "support_ticket_messages" ADD COLUMN IF NOT EXISTS "sender_id" uuid;
ALTER TABLE "support_ticket_messages" ADD COLUMN IF NOT EXISTS "message" text;
ALTER TABLE "support_ticket_messages" ADD COLUMN IF NOT EXISTS "is_internal" boolean DEFAULT false NOT NULL;
ALTER TABLE "support_ticket_messages" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "support_tickets" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "support_tickets" ADD COLUMN IF NOT EXISTS "user_id" uuid;
ALTER TABLE "support_tickets" ADD COLUMN IF NOT EXISTS "assigned_agent_id" uuid;
ALTER TABLE "support_tickets" ADD COLUMN IF NOT EXISTS "category" varchar(50) DEFAULT 'GENERAL' NOT NULL;
ALTER TABLE "support_tickets" ADD COLUMN IF NOT EXISTS "priority" varchar(20) DEFAULT 'NORMAL' NOT NULL;
ALTER TABLE "support_tickets" ADD COLUMN IF NOT EXISTS "subject" varchar(255);
ALTER TABLE "support_tickets" ADD COLUMN IF NOT EXISTS "description" text;
ALTER TABLE "support_tickets" ADD COLUMN IF NOT EXISTS "status" varchar(30) DEFAULT 'OPEN' NOT NULL;
ALTER TABLE "support_tickets" ADD COLUMN IF NOT EXISTS "resolution_notes" text;
ALTER TABLE "support_tickets" ADD COLUMN IF NOT EXISTS "resolved_at" timestamp;
ALTER TABLE "support_tickets" ADD COLUMN IF NOT EXISTS "resolved_by_id" uuid;
ALTER TABLE "support_tickets" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "support_tickets" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "sync_tombstones" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "sync_tombstones" ADD COLUMN IF NOT EXISTS "table_name" varchar(100);
ALTER TABLE "sync_tombstones" ADD COLUMN IF NOT EXISTS "record_id" uuid;
ALTER TABLE "sync_tombstones" ADD COLUMN IF NOT EXISTS "owner_user_id" uuid;
ALTER TABLE "sync_tombstones" ADD COLUMN IF NOT EXISTS "deleted_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "talent_nominations" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "talent_nominations" ADD COLUMN IF NOT EXISTS "nominated_by_user_id" uuid;
ALTER TABLE "talent_nominations" ADD COLUMN IF NOT EXISTS "nominee_name" varchar(255);
ALTER TABLE "talent_nominations" ADD COLUMN IF NOT EXISTS "nominee_contact" varchar(255);
ALTER TABLE "talent_nominations" ADD COLUMN IF NOT EXISTS "city" varchar(100);
ALTER TABLE "talent_nominations" ADD COLUMN IF NOT EXISTS "province" varchar(100);
ALTER TABLE "talent_nominations" ADD COLUMN IF NOT EXISTS "notes" text;
ALTER TABLE "talent_nominations" ADD COLUMN IF NOT EXISTS "status" varchar(50) DEFAULT 'PENDING' NOT NULL;
ALTER TABLE "talent_nominations" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "team_challenge_bouts" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "team_challenge_bouts" ADD COLUMN IF NOT EXISTS "challenge_id" uuid;
ALTER TABLE "team_challenge_bouts" ADD COLUMN IF NOT EXISTS "bout_order" integer DEFAULT 1 NOT NULL;
ALTER TABLE "team_challenge_bouts" ADD COLUMN IF NOT EXISTS "arm" varchar(10);
ALTER TABLE "team_challenge_bouts" ADD COLUMN IF NOT EXISTS "weight_category" varchar(60) DEFAULT 'Open' NOT NULL;
ALTER TABLE "team_challenge_bouts" ADD COLUMN IF NOT EXISTS "challenger_athlete_id" uuid;
ALTER TABLE "team_challenge_bouts" ADD COLUMN IF NOT EXISTS "opponent_athlete_id" uuid;
ALTER TABLE "team_challenge_bouts" ADD COLUMN IF NOT EXISTS "challenger_readiness" varchar(20) DEFAULT 'PENDING' NOT NULL;
ALTER TABLE "team_challenge_bouts" ADD COLUMN IF NOT EXISTS "opponent_readiness" varchar(20) DEFAULT 'PENDING' NOT NULL;
ALTER TABLE "team_challenge_bouts" ADD COLUMN IF NOT EXISTS "status" varchar(30) DEFAULT 'NOMINATED' NOT NULL;
ALTER TABLE "team_challenge_bouts" ADD COLUMN IF NOT EXISTS "challenger_qr_verified" boolean DEFAULT false NOT NULL;
ALTER TABLE "team_challenge_bouts" ADD COLUMN IF NOT EXISTS "opponent_qr_verified" boolean DEFAULT false NOT NULL;
ALTER TABLE "team_challenge_bouts" ADD COLUMN IF NOT EXISTS "winner_side" varchar(20);
ALTER TABLE "team_challenge_bouts" ADD COLUMN IF NOT EXISTS "winner_athlete_id" uuid;
ALTER TABLE "team_challenge_bouts" ADD COLUMN IF NOT EXISTS "score_challenger" integer;
ALTER TABLE "team_challenge_bouts" ADD COLUMN IF NOT EXISTS "score_opponent" integer;
ALTER TABLE "team_challenge_bouts" ADD COLUMN IF NOT EXISTS "match_id" uuid;
ALTER TABLE "team_challenge_bouts" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT NOW() NOT NULL;
ALTER TABLE "team_challenge_bouts" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT NOW() NOT NULL;
ALTER TABLE "team_challenges" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "team_challenges" ADD COLUMN IF NOT EXISTS "challenger_team_id" uuid;
ALTER TABLE "team_challenges" ADD COLUMN IF NOT EXISTS "opponent_team_id" uuid;
ALTER TABLE "team_challenges" ADD COLUMN IF NOT EXISTS "mode" varchar(30) DEFAULT 'FRIENDLY' NOT NULL;
ALTER TABLE "team_challenges" ADD COLUMN IF NOT EXISTS "status" varchar(40) DEFAULT 'PENDING_MIRROR' NOT NULL;
ALTER TABLE "team_challenges" ADD COLUMN IF NOT EXISTS "created_by_user_id" uuid;
ALTER TABLE "team_challenges" ADD COLUMN IF NOT EXISTS "referee_user_id" uuid;
ALTER TABLE "team_challenges" ADD COLUMN IF NOT EXISTS "referee_status" varchar(30) DEFAULT 'NONE' NOT NULL;
ALTER TABLE "team_challenges" ADD COLUMN IF NOT EXISTS "proposed_scheduled_at" timestamp;
ALTER TABLE "team_challenges" ADD COLUMN IF NOT EXISTS "proposed_venue" varchar(255);
ALTER TABLE "team_challenges" ADD COLUMN IF NOT EXISTS "proposed_city" varchar(120);
ALTER TABLE "team_challenges" ADD COLUMN IF NOT EXISTS "schedule_proposed_by_team_id" uuid;
ALTER TABLE "team_challenges" ADD COLUMN IF NOT EXISTS "schedule_confirmed_by_challenger" boolean DEFAULT false NOT NULL;
ALTER TABLE "team_challenges" ADD COLUMN IF NOT EXISTS "schedule_confirmed_by_opponent" boolean DEFAULT false NOT NULL;
ALTER TABLE "team_challenges" ADD COLUMN IF NOT EXISTS "counter_proposed_by_team_id" uuid;
ALTER TABLE "team_challenges" ADD COLUMN IF NOT EXISTS "scorecard_submitted_by_team_id" uuid;
ALTER TABLE "team_challenges" ADD COLUMN IF NOT EXISTS "challenger_score" integer DEFAULT 0 NOT NULL;
ALTER TABLE "team_challenges" ADD COLUMN IF NOT EXISTS "opponent_score" integer DEFAULT 0 NOT NULL;
ALTER TABLE "team_challenges" ADD COLUMN IF NOT EXISTS "winner_team_id" uuid;
ALTER TABLE "team_challenges" ADD COLUMN IF NOT EXISTS "notes" text;
ALTER TABLE "team_challenges" ADD COLUMN IF NOT EXISTS "completed_at" timestamp;
ALTER TABLE "team_challenges" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT NOW() NOT NULL;
ALTER TABLE "team_challenges" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT NOW() NOT NULL;
ALTER TABLE "team_members" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "team_members" ADD COLUMN IF NOT EXISTS "team_id" uuid;
ALTER TABLE "team_members" ADD COLUMN IF NOT EXISTS "athlete_id" uuid;
ALTER TABLE "team_members" ADD COLUMN IF NOT EXISTS "role" varchar(50) DEFAULT 'MEMBER' NOT NULL;
ALTER TABLE "team_members" ADD COLUMN IF NOT EXISTS "joined_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "teams" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "teams" ADD COLUMN IF NOT EXISTS "name" varchar(255);
ALTER TABLE "teams" ADD COLUMN IF NOT EXISTS "description" text;
ALTER TABLE "teams" ADD COLUMN IF NOT EXISTS "founded_at" timestamp;
ALTER TABLE "teams" ADD COLUMN IF NOT EXISTS "club_id" uuid;
ALTER TABLE "teams" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "teams" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "ticket_types" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "ticket_types" ADD COLUMN IF NOT EXISTS "event_id" uuid;
ALTER TABLE "ticket_types" ADD COLUMN IF NOT EXISTS "name" varchar(255);
ALTER TABLE "ticket_types" ADD COLUMN IF NOT EXISTS "price_cents" integer;
ALTER TABLE "ticket_types" ADD COLUMN IF NOT EXISTS "quantity_available" integer;
ALTER TABLE "ticket_types" ADD COLUMN IF NOT EXISTS "quantity_sold" integer DEFAULT 0 NOT NULL;
ALTER TABLE "ticket_types" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "ticket_types" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "tickets" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "tickets" ADD COLUMN IF NOT EXISTS "ticket_type_id" uuid;
ALTER TABLE "tickets" ADD COLUMN IF NOT EXISTS "purchaser_user_id" uuid;
ALTER TABLE "tickets" ADD COLUMN IF NOT EXISTS "stripe_payment_intent_id" varchar(255);
ALTER TABLE "tickets" ADD COLUMN IF NOT EXISTS "status" varchar(50) DEFAULT 'PENDING' NOT NULL;
ALTER TABLE "tickets" ADD COLUMN IF NOT EXISTS "purchased_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "tickets" ADD COLUMN IF NOT EXISTS "confirmation_code" varchar(255);
ALTER TABLE "tickets" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "tickets" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "tournament_matches" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "tournament_matches" ADD COLUMN IF NOT EXISTS "bracket_id" uuid;
ALTER TABLE "tournament_matches" ADD COLUMN IF NOT EXISTS "round" integer;
ALTER TABLE "tournament_matches" ADD COLUMN IF NOT EXISTS "match_index" integer;
ALTER TABLE "tournament_matches" ADD COLUMN IF NOT EXISTS "bracket_type" varchar(50) DEFAULT 'PRIMARY' NOT NULL;
ALTER TABLE "tournament_matches" ADD COLUMN IF NOT EXISTS "athlete_a_id" uuid;
ALTER TABLE "tournament_matches" ADD COLUMN IF NOT EXISTS "athlete_b_id" uuid;
ALTER TABLE "tournament_matches" ADD COLUMN IF NOT EXISTS "winner_id" uuid;
ALTER TABLE "tournament_matches" ADD COLUMN IF NOT EXISTS "score_line" varchar(50);
ALTER TABLE "tournament_matches" ADD COLUMN IF NOT EXISTS "status" varchar(50) DEFAULT 'PENDING' NOT NULL;
ALTER TABLE "tournament_matches" ADD COLUMN IF NOT EXISTS "table_id" uuid;
ALTER TABLE "tournament_matches" ADD COLUMN IF NOT EXISTS "referee_id" uuid;
ALTER TABLE "tournament_matches" ADD COLUMN IF NOT EXISTS "next_match_id" uuid;
ALTER TABLE "tournament_matches" ADD COLUMN IF NOT EXISTS "next_match_player_position" varchar(1);
ALTER TABLE "tournament_matches" ADD COLUMN IF NOT EXISTS "losers_next_match_id" uuid;
ALTER TABLE "tournament_matches" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "tournament_matches" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "tournament_table_queue" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "tournament_table_queue" ADD COLUMN IF NOT EXISTS "table_id" uuid;
ALTER TABLE "tournament_table_queue" ADD COLUMN IF NOT EXISTS "match_id" uuid;
ALTER TABLE "tournament_table_queue" ADD COLUMN IF NOT EXISTS "position" integer;
ALTER TABLE "tournament_table_queue" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "tournament_table_queue" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "user_communication_preferences" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "user_communication_preferences" ADD COLUMN IF NOT EXISTS "user_id" uuid;
ALTER TABLE "user_communication_preferences" ADD COLUMN IF NOT EXISTS "push_enabled" boolean DEFAULT true NOT NULL;
ALTER TABLE "user_communication_preferences" ADD COLUMN IF NOT EXISTS "email_enabled" boolean DEFAULT true NOT NULL;
ALTER TABLE "user_communication_preferences" ADD COLUMN IF NOT EXISTS "sms_enabled" boolean DEFAULT true NOT NULL;
ALTER TABLE "user_communication_preferences" ADD COLUMN IF NOT EXISTS "quiet_hours_enabled" boolean DEFAULT false NOT NULL;
ALTER TABLE "user_communication_preferences" ADD COLUMN IF NOT EXISTS "quiet_hours_start" varchar(5);
ALTER TABLE "user_communication_preferences" ADD COLUMN IF NOT EXISTS "quiet_hours_end" varchar(5);
ALTER TABLE "user_communication_preferences" ADD COLUMN IF NOT EXISTS "quiet_hours_timezone" varchar(50);
ALTER TABLE "user_communication_preferences" ADD COLUMN IF NOT EXISTS "categories_config" jsonb;
ALTER TABLE "user_communication_preferences" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "user_communication_preferences" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "user_device_bindings" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "user_device_bindings" ADD COLUMN IF NOT EXISTS "user_id" uuid;
ALTER TABLE "user_device_bindings" ADD COLUMN IF NOT EXISTS "install_id" varchar(128);
ALTER TABLE "user_device_bindings" ADD COLUMN IF NOT EXISTS "platform" varchar(32) DEFAULT 'unknown' NOT NULL;
ALTER TABLE "user_device_bindings" ADD COLUMN IF NOT EXISTS "attestation_signal" varchar(128);
ALTER TABLE "user_device_bindings" ADD COLUMN IF NOT EXISTS "risk_score" integer DEFAULT 0 NOT NULL;
ALTER TABLE "user_device_bindings" ADD COLUMN IF NOT EXISTS "last_seen_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "user_device_bindings" ADD COLUMN IF NOT EXISTS "revoked_at" timestamp;
ALTER TABLE "user_device_bindings" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "user_device_tokens" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "user_device_tokens" ADD COLUMN IF NOT EXISTS "user_id" uuid;
ALTER TABLE "user_device_tokens" ADD COLUMN IF NOT EXISTS "token" varchar(255);
ALTER TABLE "user_device_tokens" ADD COLUMN IF NOT EXISTS "device_type" varchar(50);
ALTER TABLE "user_device_tokens" ADD COLUMN IF NOT EXISTS "last_used_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "user_device_tokens" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "user_devices" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "user_devices" ADD COLUMN IF NOT EXISTS "user_id" uuid;
ALTER TABLE "user_devices" ADD COLUMN IF NOT EXISTS "device_id" varchar(255);
ALTER TABLE "user_devices" ADD COLUMN IF NOT EXISTS "platform" varchar(50);
ALTER TABLE "user_devices" ADD COLUMN IF NOT EXISTS "fcm_token" varchar(512);
ALTER TABLE "user_devices" ADD COLUMN IF NOT EXISTS "apns_token" varchar(512);
ALTER TABLE "user_devices" ADD COLUMN IF NOT EXISTS "app_version" varchar(50);
ALTER TABLE "user_devices" ADD COLUMN IF NOT EXISTS "locale" varchar(50);
ALTER TABLE "user_devices" ADD COLUMN IF NOT EXISTS "timezone" varchar(100);
ALTER TABLE "user_devices" ADD COLUMN IF NOT EXISTS "push_enabled" boolean DEFAULT true NOT NULL;
ALTER TABLE "user_devices" ADD COLUMN IF NOT EXISTS "last_active_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "user_devices" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "user_devices" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "user_role_grants" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "user_role_grants" ADD COLUMN IF NOT EXISTS "user_id" uuid;
ALTER TABLE "user_role_grants" ADD COLUMN IF NOT EXISTS "role" varchar(50);
ALTER TABLE "user_role_grants" ADD COLUMN IF NOT EXISTS "status" varchar(50) DEFAULT 'ACTIVE' NOT NULL;
ALTER TABLE "user_role_grants" ADD COLUMN IF NOT EXISTS "scope" varchar(100);
ALTER TABLE "user_role_grants" ADD COLUMN IF NOT EXISTS "granted_by" uuid;
ALTER TABLE "user_role_grants" ADD COLUMN IF NOT EXISTS "granted_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "user_role_grants" ADD COLUMN IF NOT EXISTS "revoked_at" timestamp;
ALTER TABLE "user_role_grants" ADD COLUMN IF NOT EXISTS "revocation_reason" text;
ALTER TABLE "user_role_grants" ADD COLUMN IF NOT EXISTS "verification_metadata" jsonb;
ALTER TABLE "user_role_grants" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "user_role_grants" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "user_sessions" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "user_sessions" ADD COLUMN IF NOT EXISTS "user_id" uuid;
ALTER TABLE "user_sessions" ADD COLUMN IF NOT EXISTS "token_family" uuid;
ALTER TABLE "user_sessions" ADD COLUMN IF NOT EXISTS "refresh_token_hash" text;
ALTER TABLE "user_sessions" ADD COLUMN IF NOT EXISTS "is_revoked" boolean DEFAULT false NOT NULL;
ALTER TABLE "user_sessions" ADD COLUMN IF NOT EXISTS "expires_at" timestamp;
ALTER TABLE "user_sessions" ADD COLUMN IF NOT EXISTS "ip_address" varchar(45);
ALTER TABLE "user_sessions" ADD COLUMN IF NOT EXISTS "user_agent" text;
ALTER TABLE "user_sessions" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "users" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "users" ADD COLUMN IF NOT EXISTS "email" varchar(255);
ALTER TABLE "users" ADD COLUMN IF NOT EXISTS "username" varchar(100);
ALTER TABLE "users" ADD COLUMN IF NOT EXISTS "password_hash" text;
ALTER TABLE "users" ADD COLUMN IF NOT EXISTS "role" varchar(50) DEFAULT 'ATHLETE' NOT NULL;
ALTER TABLE "users" ADD COLUMN IF NOT EXISTS "full_name" varchar(255);
ALTER TABLE "users" ADD COLUMN IF NOT EXISTS "is_active" boolean DEFAULT true NOT NULL;
ALTER TABLE "users" ADD COLUMN IF NOT EXISTS "mfa_secret" text;
ALTER TABLE "users" ADD COLUMN IF NOT EXISTS "mfa_enabled" boolean DEFAULT false NOT NULL;
ALTER TABLE "users" ADD COLUMN IF NOT EXISTS "mfa_recovery_codes" text;
ALTER TABLE "users" ADD COLUMN IF NOT EXISTS "google_id" varchar(255);
ALTER TABLE "users" ADD COLUMN IF NOT EXISTS "apple_id" varchar(255);
ALTER TABLE "users" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "users" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "venue_partners" ADD COLUMN IF NOT EXISTS "id" uuid DEFAULT gen_random_uuid() NOT NULL;
ALTER TABLE "venue_partners" ADD COLUMN IF NOT EXISTS "name" varchar(255);
ALTER TABLE "venue_partners" ADD COLUMN IF NOT EXISTS "city" varchar(100);
ALTER TABLE "venue_partners" ADD COLUMN IF NOT EXISTS "province" varchar(100);
ALTER TABLE "venue_partners" ADD COLUMN IF NOT EXISTS "address" text;
ALTER TABLE "venue_partners" ADD COLUMN IF NOT EXISTS "contact_info" varchar(255);
ALTER TABLE "venue_partners" ADD COLUMN IF NOT EXISTS "description" text;
ALTER TABLE "venue_partners" ADD COLUMN IF NOT EXISTS "logo_url" varchar(1024);
ALTER TABLE "venue_partners" ADD COLUMN IF NOT EXISTS "owner_user_id" uuid;
ALTER TABLE "venue_partners" ADD COLUMN IF NOT EXISTS "is_verified" boolean DEFAULT false NOT NULL;
ALTER TABLE "venue_partners" ADD COLUMN IF NOT EXISTS "created_at" timestamp DEFAULT now() NOT NULL;
ALTER TABLE "venue_partners" ADD COLUMN IF NOT EXISTS "updated_at" timestamp DEFAULT now() NOT NULL;

-- Guarded NOT NULL enforcement (only when the table has no rows yet)
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "community_posts" LIMIT 1) THEN
    ALTER TABLE "community_posts" ALTER COLUMN "external_url" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "community_posts" LIMIT 1) THEN
    ALTER TABLE "community_posts" ALTER COLUMN "platform" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "match_tables" LIMIT 1) THEN
    ALTER TABLE "match_tables" ALTER COLUMN "event_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "announcements" LIMIT 1) THEN
    ALTER TABLE "announcements" ALTER COLUMN "title" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "announcements" LIMIT 1) THEN
    ALTER TABLE "announcements" ALTER COLUMN "content" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "announcements" LIMIT 1) THEN
    ALTER TABLE "announcements" ALTER COLUMN "scope" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "announcements" LIMIT 1) THEN
    ALTER TABLE "announcements" ALTER COLUMN "created_by_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_biometric_history" LIMIT 1) THEN
    ALTER TABLE "athlete_biometric_history" ALTER COLUMN "athlete_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_biometric_history" LIMIT 1) THEN
    ALTER TABLE "athlete_biometric_history" ALTER COLUMN "field_name" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_biometric_history" LIMIT 1) THEN
    ALTER TABLE "athlete_biometric_history" ALTER COLUMN "updated_by" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_biometrics" LIMIT 1) THEN
    ALTER TABLE "athlete_biometrics" ALTER COLUMN "athlete_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_clubs" LIMIT 1) THEN
    ALTER TABLE "athlete_clubs" ALTER COLUMN "name" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_clubs" LIMIT 1) THEN
    ALTER TABLE "athlete_clubs" ALTER COLUMN "city" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_clubs" LIMIT 1) THEN
    ALTER TABLE "athlete_clubs" ALTER COLUMN "province" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_documents" LIMIT 1) THEN
    ALTER TABLE "athlete_documents" ALTER COLUMN "athlete_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_documents" LIMIT 1) THEN
    ALTER TABLE "athlete_documents" ALTER COLUMN "document_type" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_documents" LIMIT 1) THEN
    ALTER TABLE "athlete_documents" ALTER COLUMN "file_key" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_documents" LIMIT 1) THEN
    ALTER TABLE "athlete_documents" ALTER COLUMN "bucket_name" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_documents" LIMIT 1) THEN
    ALTER TABLE "athlete_documents" ALTER COLUMN "sha256_hash" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_measurements" LIMIT 1) THEN
    ALTER TABLE "athlete_measurements" ALTER COLUMN "athlete_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_profile_history" LIMIT 1) THEN
    ALTER TABLE "athlete_profile_history" ALTER COLUMN "athlete_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_profile_history" LIMIT 1) THEN
    ALTER TABLE "athlete_profile_history" ALTER COLUMN "changed_by" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_profiles" LIMIT 1) THEN
    ALTER TABLE "athlete_profiles" ALTER COLUMN "user_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_profiles" LIMIT 1) THEN
    ALTER TABLE "athlete_profiles" ALTER COLUMN "display_name" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_profiles" LIMIT 1) THEN
    ALTER TABLE "athlete_profiles" ALTER COLUMN "province" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_profiles" LIMIT 1) THEN
    ALTER TABLE "athlete_profiles" ALTER COLUMN "city" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_profiles" LIMIT 1) THEN
    ALTER TABLE "athlete_profiles" ALTER COLUMN "handedness" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_profiles" LIMIT 1) THEN
    ALTER TABLE "athlete_profiles" ALTER COLUMN "dominant_arm" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_profiles" LIMIT 1) THEN
    ALTER TABLE "athlete_profiles" ALTER COLUMN "date_of_birth" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_profiles" LIMIT 1) THEN
    ALTER TABLE "athlete_profiles" ALTER COLUMN "gender" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_profiles" LIMIT 1) THEN
    ALTER TABLE "athlete_profiles" ALTER COLUMN "weight_class" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_social_links" LIMIT 1) THEN
    ALTER TABLE "athlete_social_links" ALTER COLUMN "athlete_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "athlete_verifications" LIMIT 1) THEN
    ALTER TABLE "athlete_verifications" ALTER COLUMN "athlete_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "audit_events" LIMIT 1) THEN
    ALTER TABLE "audit_events" ALTER COLUMN "event_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "audit_events" LIMIT 1) THEN
    ALTER TABLE "audit_events" ALTER COLUMN "parent_hash" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "audit_events" LIMIT 1) THEN
    ALTER TABLE "audit_events" ALTER COLUMN "event_hash" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "audit_events" LIMIT 1) THEN
    ALTER TABLE "audit_events" ALTER COLUMN "entity_type" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "audit_events" LIMIT 1) THEN
    ALTER TABLE "audit_events" ALTER COLUMN "entity_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "audit_events" LIMIT 1) THEN
    ALTER TABLE "audit_events" ALTER COLUMN "action" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "audit_logs" LIMIT 1) THEN
    ALTER TABLE "audit_logs" ALTER COLUMN "action" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "auth_tokens" LIMIT 1) THEN
    ALTER TABLE "auth_tokens" ALTER COLUMN "user_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "auth_tokens" LIMIT 1) THEN
    ALTER TABLE "auth_tokens" ALTER COLUMN "token_hash" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "auth_tokens" LIMIT 1) THEN
    ALTER TABLE "auth_tokens" ALTER COLUMN "token_type" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "auth_tokens" LIMIT 1) THEN
    ALTER TABLE "auth_tokens" ALTER COLUMN "expires_at" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "belt_lineage" LIMIT 1) THEN
    ALTER TABLE "belt_lineage" ALTER COLUMN "title_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "belt_lineage" LIMIT 1) THEN
    ALTER TABLE "belt_lineage" ALTER COLUMN "athlete_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "belt_lineage" LIMIT 1) THEN
    ALTER TABLE "belt_lineage" ALTER COLUMN "acquired_at" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "belt_lineage" LIMIT 1) THEN
    ALTER TABLE "belt_lineage" ALTER COLUMN "reason" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "blocked_users" LIMIT 1) THEN
    ALTER TABLE "blocked_users" ALTER COLUMN "blocker_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "blocked_users" LIMIT 1) THEN
    ALTER TABLE "blocked_users" ALTER COLUMN "blocked_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "bracket_seeds" LIMIT 1) THEN
    ALTER TABLE "bracket_seeds" ALTER COLUMN "bracket_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "bracket_seeds" LIMIT 1) THEN
    ALTER TABLE "bracket_seeds" ALTER COLUMN "athlete_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "bracket_seeds" LIMIT 1) THEN
    ALTER TABLE "bracket_seeds" ALTER COLUMN "seed_position" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "brackets" LIMIT 1) THEN
    ALTER TABLE "brackets" ALTER COLUMN "event_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "brackets" LIMIT 1) THEN
    ALTER TABLE "brackets" ALTER COLUMN "name" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "brackets" LIMIT 1) THEN
    ALTER TABLE "brackets" ALTER COLUMN "format" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "brackets" LIMIT 1) THEN
    ALTER TABLE "brackets" ALTER COLUMN "division" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "brackets" LIMIT 1) THEN
    ALTER TABLE "brackets" ALTER COLUMN "weight_class" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "brackets" LIMIT 1) THEN
    ALTER TABLE "brackets" ALTER COLUMN "arm" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "championship_challenges" LIMIT 1) THEN
    ALTER TABLE "championship_challenges" ALTER COLUMN "title_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "championship_challenges" LIMIT 1) THEN
    ALTER TABLE "championship_challenges" ALTER COLUMN "challenger_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "championship_titles" LIMIT 1) THEN
    ALTER TABLE "championship_titles" ALTER COLUMN "name" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "championship_titles" LIMIT 1) THEN
    ALTER TABLE "championship_titles" ALTER COLUMN "arm" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "championship_titles" LIMIT 1) THEN
    ALTER TABLE "championship_titles" ALTER COLUMN "division" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "championship_titles" LIMIT 1) THEN
    ALTER TABLE "championship_titles" ALTER COLUMN "weight_class" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "community_posts" LIMIT 1) THEN
    ALTER TABLE "community_posts" ALTER COLUMN "athlete_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "community_posts" LIMIT 1) THEN
    ALTER TABLE "community_posts" ALTER COLUMN "media_type" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "community_posts" LIMIT 1) THEN
    ALTER TABLE "community_posts" ALTER COLUMN "file_key" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "community_posts" LIMIT 1) THEN
    ALTER TABLE "community_posts" ALTER COLUMN "bucket_name" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "conversation_participants" LIMIT 1) THEN
    ALTER TABLE "conversation_participants" ALTER COLUMN "conversation_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "conversation_participants" LIMIT 1) THEN
    ALTER TABLE "conversation_participants" ALTER COLUMN "user_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "dispute_comments" LIMIT 1) THEN
    ALTER TABLE "dispute_comments" ALTER COLUMN "dispute_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "dispute_comments" LIMIT 1) THEN
    ALTER TABLE "dispute_comments" ALTER COLUMN "author_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "dispute_comments" LIMIT 1) THEN
    ALTER TABLE "dispute_comments" ALTER COLUMN "comment" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "dispute_evidence" LIMIT 1) THEN
    ALTER TABLE "dispute_evidence" ALTER COLUMN "dispute_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "dispute_evidence" LIMIT 1) THEN
    ALTER TABLE "dispute_evidence" ALTER COLUMN "submitter_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "dispute_evidence" LIMIT 1) THEN
    ALTER TABLE "dispute_evidence" ALTER COLUMN "file_url" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "dispute_evidence" LIMIT 1) THEN
    ALTER TABLE "dispute_evidence" ALTER COLUMN "file_type" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "dispute_evidence" LIMIT 1) THEN
    ALTER TABLE "dispute_evidence" ALTER COLUMN "sha256_hash" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "disputes" LIMIT 1) THEN
    ALTER TABLE "disputes" ALTER COLUMN "creator_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "disputes" LIMIT 1) THEN
    ALTER TABLE "disputes" ALTER COLUMN "title" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "disputes" LIMIT 1) THEN
    ALTER TABLE "disputes" ALTER COLUMN "description" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "elo_ledger" LIMIT 1) THEN
    ALTER TABLE "elo_ledger" ALTER COLUMN "match_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "elo_ledger" LIMIT 1) THEN
    ALTER TABLE "elo_ledger" ALTER COLUMN "athlete_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "elo_ledger" LIMIT 1) THEN
    ALTER TABLE "elo_ledger" ALTER COLUMN "arm" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "elo_ledger" LIMIT 1) THEN
    ALTER TABLE "elo_ledger" ALTER COLUMN "previous_elo" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "elo_ledger" LIMIT 1) THEN
    ALTER TABLE "elo_ledger" ALTER COLUMN "new_elo" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "elo_ledger" LIMIT 1) THEN
    ALTER TABLE "elo_ledger" ALTER COLUMN "elo_delta" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "event_registrations" LIMIT 1) THEN
    ALTER TABLE "event_registrations" ALTER COLUMN "event_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "event_registrations" LIMIT 1) THEN
    ALTER TABLE "event_registrations" ALTER COLUMN "athlete_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "event_registrations" LIMIT 1) THEN
    ALTER TABLE "event_registrations" ALTER COLUMN "division" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "event_registrations" LIMIT 1) THEN
    ALTER TABLE "event_registrations" ALTER COLUMN "weight_class" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "event_registrations" LIMIT 1) THEN
    ALTER TABLE "event_registrations" ALTER COLUMN "arm" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "events" LIMIT 1) THEN
    ALTER TABLE "events" ALTER COLUMN "name" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "events" LIMIT 1) THEN
    ALTER TABLE "events" ALTER COLUMN "start_date" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "events" LIMIT 1) THEN
    ALTER TABLE "events" ALTER COLUMN "end_date" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "events" LIMIT 1) THEN
    ALTER TABLE "events" ALTER COLUMN "registration_start" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "events" LIMIT 1) THEN
    ALTER TABLE "events" ALTER COLUMN "registration_end" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "events" LIMIT 1) THEN
    ALTER TABLE "events" ALTER COLUMN "province" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "events" LIMIT 1) THEN
    ALTER TABLE "events" ALTER COLUMN "city" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "events" LIMIT 1) THEN
    ALTER TABLE "events" ALTER COLUMN "venue" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "events" LIMIT 1) THEN
    ALTER TABLE "events" ALTER COLUMN "capacity" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "follows" LIMIT 1) THEN
    ALTER TABLE "follows" ALTER COLUMN "follower_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "follows" LIMIT 1) THEN
    ALTER TABLE "follows" ALTER COLUMN "following_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "informal_event_participants" LIMIT 1) THEN
    ALTER TABLE "informal_event_participants" ALTER COLUMN "informal_event_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "informal_event_participants" LIMIT 1) THEN
    ALTER TABLE "informal_event_participants" ALTER COLUMN "user_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "informal_events" LIMIT 1) THEN
    ALTER TABLE "informal_events" ALTER COLUMN "created_by_user_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "informal_events" LIMIT 1) THEN
    ALTER TABLE "informal_events" ALTER COLUMN "title" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "informal_events" LIMIT 1) THEN
    ALTER TABLE "informal_events" ALTER COLUMN "description" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "informal_events" LIMIT 1) THEN
    ALTER TABLE "informal_events" ALTER COLUMN "city" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "informal_events" LIMIT 1) THEN
    ALTER TABLE "informal_events" ALTER COLUMN "scheduled_at" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "manual_payment_submissions" LIMIT 1) THEN
    ALTER TABLE "manual_payment_submissions" ALTER COLUMN "event_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "manual_payment_submissions" LIMIT 1) THEN
    ALTER TABLE "manual_payment_submissions" ALTER COLUMN "scope_key" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "manual_payment_submissions" LIMIT 1) THEN
    ALTER TABLE "manual_payment_submissions" ALTER COLUMN "registration_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "manual_payment_submissions" LIMIT 1) THEN
    ALTER TABLE "manual_payment_submissions" ALTER COLUMN "athlete_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "manual_payment_submissions" LIMIT 1) THEN
    ALTER TABLE "manual_payment_submissions" ALTER COLUMN "user_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "manual_payment_submissions" LIMIT 1) THEN
    ALTER TABLE "manual_payment_submissions" ALTER COLUMN "payment_method" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "manual_payment_submissions" LIMIT 1) THEN
    ALTER TABLE "manual_payment_submissions" ALTER COLUMN "amount_pkr" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "match_tables" LIMIT 1) THEN
    ALTER TABLE "match_tables" ALTER COLUMN "name" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "matches" LIMIT 1) THEN
    ALTER TABLE "matches" ALTER COLUMN "challenger_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "matches" LIMIT 1) THEN
    ALTER TABLE "matches" ALTER COLUMN "opponent_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "matches" LIMIT 1) THEN
    ALTER TABLE "matches" ALTER COLUMN "arm" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "matches" LIMIT 1) THEN
    ALTER TABLE "matches" ALTER COLUMN "referee_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "matches" LIMIT 1) THEN
    ALTER TABLE "matches" ALTER COLUMN "winner_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "matches" LIMIT 1) THEN
    ALTER TABLE "matches" ALTER COLUMN "score_line" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "messages" LIMIT 1) THEN
    ALTER TABLE "messages" ALTER COLUMN "conversation_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "messages" LIMIT 1) THEN
    ALTER TABLE "messages" ALTER COLUMN "sender_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "messages" LIMIT 1) THEN
    ALTER TABLE "messages" ALTER COLUMN "content" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "notifications" LIMIT 1) THEN
    ALTER TABLE "notifications" ALTER COLUMN "user_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "notifications" LIMIT 1) THEN
    ALTER TABLE "notifications" ALTER COLUMN "title" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "notifications" LIMIT 1) THEN
    ALTER TABLE "notifications" ALTER COLUMN "content" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "notifications" LIMIT 1) THEN
    ALTER TABLE "notifications" ALTER COLUMN "category" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "official_certificates" LIMIT 1) THEN
    ALTER TABLE "official_certificates" ALTER COLUMN "certificate_type" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "official_certificates" LIMIT 1) THEN
    ALTER TABLE "official_certificates" ALTER COLUMN "issuer_user_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "official_certificates" LIMIT 1) THEN
    ALTER TABLE "official_certificates" ALTER COLUMN "idempotency_key" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "official_weighins" LIMIT 1) THEN
    ALTER TABLE "official_weighins" ALTER COLUMN "registration_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "official_weighins" LIMIT 1) THEN
    ALTER TABLE "official_weighins" ALTER COLUMN "attempt_number" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "official_weighins" LIMIT 1) THEN
    ALTER TABLE "official_weighins" ALTER COLUMN "weight" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "official_weighins" LIMIT 1) THEN
    ALTER TABLE "official_weighins" ALTER COLUMN "status" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "official_weighins" LIMIT 1) THEN
    ALTER TABLE "official_weighins" ALTER COLUMN "certified_by" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "organizations" LIMIT 1) THEN
    ALTER TABLE "organizations" ALTER COLUMN "name" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "organizations" LIMIT 1) THEN
    ALTER TABLE "organizations" ALTER COLUMN "slug" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "organizations" LIMIT 1) THEN
    ALTER TABLE "organizations" ALTER COLUMN "access_code_hash" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "organizations" LIMIT 1) THEN
    ALTER TABLE "organizations" ALTER COLUMN "province" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "payments" LIMIT 1) THEN
    ALTER TABLE "payments" ALTER COLUMN "event_registration_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "payments" LIMIT 1) THEN
    ALTER TABLE "payments" ALTER COLUMN "amount_cents" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "payments" LIMIT 1) THEN
    ALTER TABLE "payments" ALTER COLUMN "stripe_payment_intent_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "pending_actions" LIMIT 1) THEN
    ALTER TABLE "pending_actions" ALTER COLUMN "user_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "pending_actions" LIMIT 1) THEN
    ALTER TABLE "pending_actions" ALTER COLUMN "idempotency_key" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "pending_actions" LIMIT 1) THEN
    ALTER TABLE "pending_actions" ALTER COLUMN "action_type" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "pending_actions" LIMIT 1) THEN
    ALTER TABLE "pending_actions" ALTER COLUMN "payload" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "phone_otp_challenges" LIMIT 1) THEN
    ALTER TABLE "phone_otp_challenges" ALTER COLUMN "phone_e164" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "phone_otp_challenges" LIMIT 1) THEN
    ALTER TABLE "phone_otp_challenges" ALTER COLUMN "phone_hash" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "phone_otp_challenges" LIMIT 1) THEN
    ALTER TABLE "phone_otp_challenges" ALTER COLUMN "otp_salt" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "phone_otp_challenges" LIMIT 1) THEN
    ALTER TABLE "phone_otp_challenges" ALTER COLUMN "otp_hash" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "phone_otp_challenges" LIMIT 1) THEN
    ALTER TABLE "phone_otp_challenges" ALTER COLUMN "expires_at" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "post_comments" LIMIT 1) THEN
    ALTER TABLE "post_comments" ALTER COLUMN "post_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "post_comments" LIMIT 1) THEN
    ALTER TABLE "post_comments" ALTER COLUMN "athlete_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "post_comments" LIMIT 1) THEN
    ALTER TABLE "post_comments" ALTER COLUMN "body" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "post_likes" LIMIT 1) THEN
    ALTER TABLE "post_likes" ALTER COLUMN "post_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "post_likes" LIMIT 1) THEN
    ALTER TABLE "post_likes" ALTER COLUMN "athlete_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "prestige_metrics" LIMIT 1) THEN
    ALTER TABLE "prestige_metrics" ALTER COLUMN "athlete_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "processed_stripe_events" LIMIT 1) THEN
    ALTER TABLE "processed_stripe_events" ALTER COLUMN "id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "radar_beacons" LIMIT 1) THEN
    ALTER TABLE "radar_beacons" ALTER COLUMN "user_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "radar_beacons" LIMIT 1) THEN
    ALTER TABLE "radar_beacons" ALTER COLUMN "beacon_type" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "radar_beacons" LIMIT 1) THEN
    ALTER TABLE "radar_beacons" ALTER COLUMN "title" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "radar_beacons" LIMIT 1) THEN
    ALTER TABLE "radar_beacons" ALTER COLUMN "latitude" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "radar_beacons" LIMIT 1) THEN
    ALTER TABLE "radar_beacons" ALTER COLUMN "longitude" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "radar_beacons" LIMIT 1) THEN
    ALTER TABLE "radar_beacons" ALTER COLUMN "expires_at" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "ranking_snapshots" LIMIT 1) THEN
    ALTER TABLE "ranking_snapshots" ALTER COLUMN "athlete_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "ranking_snapshots" LIMIT 1) THEN
    ALTER TABLE "ranking_snapshots" ALTER COLUMN "snapshot_type" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "ranking_snapshots" LIMIT 1) THEN
    ALTER TABLE "ranking_snapshots" ALTER COLUMN "arm" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "ranking_snapshots" LIMIT 1) THEN
    ALTER TABLE "ranking_snapshots" ALTER COLUMN "division" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "ranking_snapshots" LIMIT 1) THEN
    ALTER TABLE "ranking_snapshots" ALTER COLUMN "weight_class" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "ranking_snapshots" LIMIT 1) THEN
    ALTER TABLE "ranking_snapshots" ALTER COLUMN "elo_rating" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "ranking_snapshots" LIMIT 1) THEN
    ALTER TABLE "ranking_snapshots" ALTER COLUMN "rank" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "ranking_snapshots" LIMIT 1) THEN
    ALTER TABLE "ranking_snapshots" ALTER COLUMN "snapshot_date" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "referee_certifications" LIMIT 1) THEN
    ALTER TABLE "referee_certifications" ALTER COLUMN "user_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "referee_certifications" LIMIT 1) THEN
    ALTER TABLE "referee_certifications" ALTER COLUMN "certification_level" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "referee_certifications" LIMIT 1) THEN
    ALTER TABLE "referee_certifications" ALTER COLUMN "issued_at" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "referee_certifications" LIMIT 1) THEN
    ALTER TABLE "referee_certifications" ALTER COLUMN "issuing_body" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "role_applications" LIMIT 1) THEN
    ALTER TABLE "role_applications" ALTER COLUMN "user_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "role_applications" LIMIT 1) THEN
    ALTER TABLE "role_applications" ALTER COLUMN "role" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "sanctions" LIMIT 1) THEN
    ALTER TABLE "sanctions" ALTER COLUMN "user_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "sanctions" LIMIT 1) THEN
    ALTER TABLE "sanctions" ALTER COLUMN "type" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "sanctions" LIMIT 1) THEN
    ALTER TABLE "sanctions" ALTER COLUMN "reason" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "sanctions" LIMIT 1) THEN
    ALTER TABLE "sanctions" ALTER COLUMN "issued_by_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "sanctions" LIMIT 1) THEN
    ALTER TABLE "sanctions" ALTER COLUMN "starts_at" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "scheduled_jobs" LIMIT 1) THEN
    ALTER TABLE "scheduled_jobs" ALTER COLUMN "job_type" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "scheduled_jobs" LIMIT 1) THEN
    ALTER TABLE "scheduled_jobs" ALTER COLUMN "scheduled_for" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "sparring_invites" LIMIT 1) THEN
    ALTER TABLE "sparring_invites" ALTER COLUMN "sender_team_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "sparring_invites" LIMIT 1) THEN
    ALTER TABLE "sparring_invites" ALTER COLUMN "recipient_team_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "sparring_invites" LIMIT 1) THEN
    ALTER TABLE "sparring_invites" ALTER COLUMN "creator_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "support_ticket_messages" LIMIT 1) THEN
    ALTER TABLE "support_ticket_messages" ALTER COLUMN "ticket_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "support_ticket_messages" LIMIT 1) THEN
    ALTER TABLE "support_ticket_messages" ALTER COLUMN "sender_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "support_ticket_messages" LIMIT 1) THEN
    ALTER TABLE "support_ticket_messages" ALTER COLUMN "message" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "support_tickets" LIMIT 1) THEN
    ALTER TABLE "support_tickets" ALTER COLUMN "user_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "support_tickets" LIMIT 1) THEN
    ALTER TABLE "support_tickets" ALTER COLUMN "subject" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "support_tickets" LIMIT 1) THEN
    ALTER TABLE "support_tickets" ALTER COLUMN "description" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "sync_tombstones" LIMIT 1) THEN
    ALTER TABLE "sync_tombstones" ALTER COLUMN "table_name" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "sync_tombstones" LIMIT 1) THEN
    ALTER TABLE "sync_tombstones" ALTER COLUMN "record_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "talent_nominations" LIMIT 1) THEN
    ALTER TABLE "talent_nominations" ALTER COLUMN "nominated_by_user_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "talent_nominations" LIMIT 1) THEN
    ALTER TABLE "talent_nominations" ALTER COLUMN "nominee_name" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "talent_nominations" LIMIT 1) THEN
    ALTER TABLE "talent_nominations" ALTER COLUMN "city" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "talent_nominations" LIMIT 1) THEN
    ALTER TABLE "talent_nominations" ALTER COLUMN "province" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "team_challenge_bouts" LIMIT 1) THEN
    ALTER TABLE "team_challenge_bouts" ALTER COLUMN "challenge_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "team_challenge_bouts" LIMIT 1) THEN
    ALTER TABLE "team_challenge_bouts" ALTER COLUMN "arm" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "team_challenge_bouts" LIMIT 1) THEN
    ALTER TABLE "team_challenge_bouts" ALTER COLUMN "challenger_athlete_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "team_challenges" LIMIT 1) THEN
    ALTER TABLE "team_challenges" ALTER COLUMN "challenger_team_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "team_challenges" LIMIT 1) THEN
    ALTER TABLE "team_challenges" ALTER COLUMN "opponent_team_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "team_challenges" LIMIT 1) THEN
    ALTER TABLE "team_challenges" ALTER COLUMN "created_by_user_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "team_members" LIMIT 1) THEN
    ALTER TABLE "team_members" ALTER COLUMN "team_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "team_members" LIMIT 1) THEN
    ALTER TABLE "team_members" ALTER COLUMN "athlete_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "teams" LIMIT 1) THEN
    ALTER TABLE "teams" ALTER COLUMN "name" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "ticket_types" LIMIT 1) THEN
    ALTER TABLE "ticket_types" ALTER COLUMN "event_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "ticket_types" LIMIT 1) THEN
    ALTER TABLE "ticket_types" ALTER COLUMN "name" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "ticket_types" LIMIT 1) THEN
    ALTER TABLE "ticket_types" ALTER COLUMN "price_cents" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "ticket_types" LIMIT 1) THEN
    ALTER TABLE "ticket_types" ALTER COLUMN "quantity_available" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "tickets" LIMIT 1) THEN
    ALTER TABLE "tickets" ALTER COLUMN "ticket_type_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "tickets" LIMIT 1) THEN
    ALTER TABLE "tickets" ALTER COLUMN "purchaser_user_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "tickets" LIMIT 1) THEN
    ALTER TABLE "tickets" ALTER COLUMN "confirmation_code" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "tournament_matches" LIMIT 1) THEN
    ALTER TABLE "tournament_matches" ALTER COLUMN "bracket_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "tournament_matches" LIMIT 1) THEN
    ALTER TABLE "tournament_matches" ALTER COLUMN "round" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "tournament_matches" LIMIT 1) THEN
    ALTER TABLE "tournament_matches" ALTER COLUMN "match_index" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "tournament_table_queue" LIMIT 1) THEN
    ALTER TABLE "tournament_table_queue" ALTER COLUMN "table_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "tournament_table_queue" LIMIT 1) THEN
    ALTER TABLE "tournament_table_queue" ALTER COLUMN "match_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "tournament_table_queue" LIMIT 1) THEN
    ALTER TABLE "tournament_table_queue" ALTER COLUMN "position" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "user_communication_preferences" LIMIT 1) THEN
    ALTER TABLE "user_communication_preferences" ALTER COLUMN "user_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "user_device_bindings" LIMIT 1) THEN
    ALTER TABLE "user_device_bindings" ALTER COLUMN "user_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "user_device_bindings" LIMIT 1) THEN
    ALTER TABLE "user_device_bindings" ALTER COLUMN "install_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "user_device_tokens" LIMIT 1) THEN
    ALTER TABLE "user_device_tokens" ALTER COLUMN "user_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "user_device_tokens" LIMIT 1) THEN
    ALTER TABLE "user_device_tokens" ALTER COLUMN "token" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "user_device_tokens" LIMIT 1) THEN
    ALTER TABLE "user_device_tokens" ALTER COLUMN "device_type" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "user_devices" LIMIT 1) THEN
    ALTER TABLE "user_devices" ALTER COLUMN "user_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "user_devices" LIMIT 1) THEN
    ALTER TABLE "user_devices" ALTER COLUMN "device_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "user_devices" LIMIT 1) THEN
    ALTER TABLE "user_devices" ALTER COLUMN "platform" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "user_role_grants" LIMIT 1) THEN
    ALTER TABLE "user_role_grants" ALTER COLUMN "user_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "user_role_grants" LIMIT 1) THEN
    ALTER TABLE "user_role_grants" ALTER COLUMN "role" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "user_sessions" LIMIT 1) THEN
    ALTER TABLE "user_sessions" ALTER COLUMN "user_id" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "user_sessions" LIMIT 1) THEN
    ALTER TABLE "user_sessions" ALTER COLUMN "token_family" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "user_sessions" LIMIT 1) THEN
    ALTER TABLE "user_sessions" ALTER COLUMN "refresh_token_hash" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "user_sessions" LIMIT 1) THEN
    ALTER TABLE "user_sessions" ALTER COLUMN "expires_at" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "users" LIMIT 1) THEN
    ALTER TABLE "users" ALTER COLUMN "email" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "users" LIMIT 1) THEN
    ALTER TABLE "users" ALTER COLUMN "username" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "users" LIMIT 1) THEN
    ALTER TABLE "users" ALTER COLUMN "password_hash" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "users" LIMIT 1) THEN
    ALTER TABLE "users" ALTER COLUMN "full_name" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "venue_partners" LIMIT 1) THEN
    ALTER TABLE "venue_partners" ALTER COLUMN "name" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "venue_partners" LIMIT 1) THEN
    ALTER TABLE "venue_partners" ALTER COLUMN "city" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "venue_partners" LIMIT 1) THEN
    ALTER TABLE "venue_partners" ALTER COLUMN "province" SET NOT NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM "venue_partners" LIMIT 1) THEN
    ALTER TABLE "venue_partners" ALTER COLUMN "address" SET NOT NULL;
  END IF;
END $$;

-- ===== S3: foreign keys (guarded) =====
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'announcements_created_by_id_users_id_fk' AND conrelid = 'public.announcements'::regclass) THEN
    ALTER TABLE "announcements" ADD CONSTRAINT "announcements_created_by_id_users_id_fk" FOREIGN KEY ("created_by_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'athlete_biometrics_athlete_id_users_id_fk' AND conrelid = 'public.athlete_biometrics'::regclass) THEN
    ALTER TABLE "athlete_biometrics" ADD CONSTRAINT "athlete_biometrics_athlete_id_users_id_fk" FOREIGN KEY ("athlete_id") REFERENCES "users" ("id") ON DELETE RESTRICT;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'athlete_documents_athlete_id_users_id_fk' AND conrelid = 'public.athlete_documents'::regclass) THEN
    ALTER TABLE "athlete_documents" ADD CONSTRAINT "athlete_documents_athlete_id_users_id_fk" FOREIGN KEY ("athlete_id") REFERENCES "users" ("id") ON DELETE RESTRICT;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'athlete_measurements_athlete_id_users_id_fk' AND conrelid = 'public.athlete_measurements'::regclass) THEN
    ALTER TABLE "athlete_measurements" ADD CONSTRAINT "athlete_measurements_athlete_id_users_id_fk" FOREIGN KEY ("athlete_id") REFERENCES "users" ("id") ON DELETE RESTRICT;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'athlete_profile_history_athlete_id_users_id_fk' AND conrelid = 'public.athlete_profile_history'::regclass) THEN
    ALTER TABLE "athlete_profile_history" ADD CONSTRAINT "athlete_profile_history_athlete_id_users_id_fk" FOREIGN KEY ("athlete_id") REFERENCES "users" ("id") ON DELETE RESTRICT;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'athlete_profile_history_changed_by_users_id_fk' AND conrelid = 'public.athlete_profile_history'::regclass) THEN
    ALTER TABLE "athlete_profile_history" ADD CONSTRAINT "athlete_profile_history_changed_by_users_id_fk" FOREIGN KEY ("changed_by") REFERENCES "users" ("id") ON DELETE RESTRICT;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'athlete_profiles_user_id_users_id_fk' AND conrelid = 'public.athlete_profiles'::regclass) THEN
    ALTER TABLE "athlete_profiles" ADD CONSTRAINT "athlete_profiles_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "users" ("id") ON DELETE RESTRICT;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'athlete_profiles_club_id_athlete_clubs_id_fk' AND conrelid = 'public.athlete_profiles'::regclass) THEN
    ALTER TABLE "athlete_profiles" ADD CONSTRAINT "athlete_profiles_club_id_athlete_clubs_id_fk" FOREIGN KEY ("club_id") REFERENCES "athlete_clubs" ("id") ON DELETE RESTRICT;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'athlete_social_links_athlete_id_users_id_fk' AND conrelid = 'public.athlete_social_links'::regclass) THEN
    ALTER TABLE "athlete_social_links" ADD CONSTRAINT "athlete_social_links_athlete_id_users_id_fk" FOREIGN KEY ("athlete_id") REFERENCES "users" ("id") ON DELETE RESTRICT;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'athlete_verifications_athlete_id_users_id_fk' AND conrelid = 'public.athlete_verifications'::regclass) THEN
    ALTER TABLE "athlete_verifications" ADD CONSTRAINT "athlete_verifications_athlete_id_users_id_fk" FOREIGN KEY ("athlete_id") REFERENCES "users" ("id") ON DELETE RESTRICT;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'athlete_verifications_reviewer_id_users_id_fk' AND conrelid = 'public.athlete_verifications'::regclass) THEN
    ALTER TABLE "athlete_verifications" ADD CONSTRAINT "athlete_verifications_reviewer_id_users_id_fk" FOREIGN KEY ("reviewer_id") REFERENCES "users" ("id") ON DELETE RESTRICT;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'audit_events_actor_id_users_id_fk' AND conrelid = 'public.audit_events'::regclass) THEN
    ALTER TABLE "audit_events" ADD CONSTRAINT "audit_events_actor_id_users_id_fk" FOREIGN KEY ("actor_id") REFERENCES "users" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'audit_logs_user_id_users_id_fk' AND conrelid = 'public.audit_logs'::regclass) THEN
    ALTER TABLE "audit_logs" ADD CONSTRAINT "audit_logs_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "users" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'belt_lineage_title_id_championship_titles_id_fk' AND conrelid = 'public.belt_lineage'::regclass) THEN
    ALTER TABLE "belt_lineage" ADD CONSTRAINT "belt_lineage_title_id_championship_titles_id_fk" FOREIGN KEY ("title_id") REFERENCES "championship_titles" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'belt_lineage_athlete_id_athlete_profiles_id_fk' AND conrelid = 'public.belt_lineage'::regclass) THEN
    ALTER TABLE "belt_lineage" ADD CONSTRAINT "belt_lineage_athlete_id_athlete_profiles_id_fk" FOREIGN KEY ("athlete_id") REFERENCES "athlete_profiles" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'bracket_seeds_bracket_id_brackets_id_fk' AND conrelid = 'public.bracket_seeds'::regclass) THEN
    ALTER TABLE "bracket_seeds" ADD CONSTRAINT "bracket_seeds_bracket_id_brackets_id_fk" FOREIGN KEY ("bracket_id") REFERENCES "brackets" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'bracket_seeds_athlete_id_athlete_profiles_id_fk' AND conrelid = 'public.bracket_seeds'::regclass) THEN
    ALTER TABLE "bracket_seeds" ADD CONSTRAINT "bracket_seeds_athlete_id_athlete_profiles_id_fk" FOREIGN KEY ("athlete_id") REFERENCES "athlete_profiles" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'brackets_event_id_events_id_fk' AND conrelid = 'public.brackets'::regclass) THEN
    ALTER TABLE "brackets" ADD CONSTRAINT "brackets_event_id_events_id_fk" FOREIGN KEY ("event_id") REFERENCES "events" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'championship_challenges_title_id_championship_titles_id_fk' AND conrelid = 'public.championship_challenges'::regclass) THEN
    ALTER TABLE "championship_challenges" ADD CONSTRAINT "championship_challenges_title_id_championship_titles_id_fk" FOREIGN KEY ("title_id") REFERENCES "championship_titles" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'championship_challenges_challenger_id_athlete_profiles_id_fk' AND conrelid = 'public.championship_challenges'::regclass) THEN
    ALTER TABLE "championship_challenges" ADD CONSTRAINT "championship_challenges_challenger_id_athlete_profiles_id_fk" FOREIGN KEY ("challenger_id") REFERENCES "athlete_profiles" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'championship_titles_active_champion_id_athlete_profiles_id_fk' AND conrelid = 'public.championship_titles'::regclass) THEN
    ALTER TABLE "championship_titles" ADD CONSTRAINT "championship_titles_active_champion_id_athlete_profiles_id_fk" FOREIGN KEY ("active_champion_id") REFERENCES "athlete_profiles" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'conversation_participants_conversation_id_conversations_id_fk' AND conrelid = 'public.conversation_participants'::regclass) THEN
    ALTER TABLE "conversation_participants" ADD CONSTRAINT "conversation_participants_conversation_id_conversations_id_fk" FOREIGN KEY ("conversation_id") REFERENCES "conversations" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'conversation_participants_user_id_users_id_fk' AND conrelid = 'public.conversation_participants'::regclass) THEN
    ALTER TABLE "conversation_participants" ADD CONSTRAINT "conversation_participants_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'dispute_comments_dispute_id_disputes_id_fk' AND conrelid = 'public.dispute_comments'::regclass) THEN
    ALTER TABLE "dispute_comments" ADD CONSTRAINT "dispute_comments_dispute_id_disputes_id_fk" FOREIGN KEY ("dispute_id") REFERENCES "disputes" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'dispute_comments_author_id_users_id_fk' AND conrelid = 'public.dispute_comments'::regclass) THEN
    ALTER TABLE "dispute_comments" ADD CONSTRAINT "dispute_comments_author_id_users_id_fk" FOREIGN KEY ("author_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'dispute_evidence_dispute_id_disputes_id_fk' AND conrelid = 'public.dispute_evidence'::regclass) THEN
    ALTER TABLE "dispute_evidence" ADD CONSTRAINT "dispute_evidence_dispute_id_disputes_id_fk" FOREIGN KEY ("dispute_id") REFERENCES "disputes" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'dispute_evidence_submitter_id_users_id_fk' AND conrelid = 'public.dispute_evidence'::regclass) THEN
    ALTER TABLE "dispute_evidence" ADD CONSTRAINT "dispute_evidence_submitter_id_users_id_fk" FOREIGN KEY ("submitter_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'disputes_match_id_tournament_matches_id_fk' AND conrelid = 'public.disputes'::regclass) THEN
    ALTER TABLE "disputes" ADD CONSTRAINT "disputes_match_id_tournament_matches_id_fk" FOREIGN KEY ("match_id") REFERENCES "tournament_matches" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'disputes_creator_id_users_id_fk' AND conrelid = 'public.disputes'::regclass) THEN
    ALTER TABLE "disputes" ADD CONSTRAINT "disputes_creator_id_users_id_fk" FOREIGN KEY ("creator_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'disputes_assigned_reviewer_id_users_id_fk' AND conrelid = 'public.disputes'::regclass) THEN
    ALTER TABLE "disputes" ADD CONSTRAINT "disputes_assigned_reviewer_id_users_id_fk" FOREIGN KEY ("assigned_reviewer_id") REFERENCES "users" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'elo_ledger_match_id_matches_id_fk' AND conrelid = 'public.elo_ledger'::regclass) THEN
    ALTER TABLE "elo_ledger" ADD CONSTRAINT "elo_ledger_match_id_matches_id_fk" FOREIGN KEY ("match_id") REFERENCES "matches" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'elo_ledger_athlete_id_athlete_profiles_id_fk' AND conrelid = 'public.elo_ledger'::regclass) THEN
    ALTER TABLE "elo_ledger" ADD CONSTRAINT "elo_ledger_athlete_id_athlete_profiles_id_fk" FOREIGN KEY ("athlete_id") REFERENCES "athlete_profiles" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'event_registrations_event_id_events_id_fk' AND conrelid = 'public.event_registrations'::regclass) THEN
    ALTER TABLE "event_registrations" ADD CONSTRAINT "event_registrations_event_id_events_id_fk" FOREIGN KEY ("event_id") REFERENCES "events" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'event_registrations_athlete_id_athlete_profiles_id_fk' AND conrelid = 'public.event_registrations'::regclass) THEN
    ALTER TABLE "event_registrations" ADD CONSTRAINT "event_registrations_athlete_id_athlete_profiles_id_fk" FOREIGN KEY ("athlete_id") REFERENCES "athlete_profiles" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'event_registrations_approved_by_users_id_fk' AND conrelid = 'public.event_registrations'::regclass) THEN
    ALTER TABLE "event_registrations" ADD CONSTRAINT "event_registrations_approved_by_users_id_fk" FOREIGN KEY ("approved_by") REFERENCES "users" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'event_registrations_checked_in_by_users_id_fk' AND conrelid = 'public.event_registrations'::regclass) THEN
    ALTER TABLE "event_registrations" ADD CONSTRAINT "event_registrations_checked_in_by_users_id_fk" FOREIGN KEY ("checked_in_by") REFERENCES "users" ("id");
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'events_organizer_id_users_id_fk' AND conrelid = 'public.events'::regclass) THEN
    ALTER TABLE "events" ADD CONSTRAINT "events_organizer_id_users_id_fk" FOREIGN KEY ("organizer_id") REFERENCES "users" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'events_organization_id_organizations_id_fk' AND conrelid = 'public.events'::regclass) THEN
    ALTER TABLE "events" ADD CONSTRAINT "events_organization_id_organizations_id_fk" FOREIGN KEY ("organization_id") REFERENCES "organizations" ("id");
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'follows_follower_id_athlete_profiles_id_fk' AND conrelid = 'public.follows'::regclass) THEN
    ALTER TABLE "follows" ADD CONSTRAINT "follows_follower_id_athlete_profiles_id_fk" FOREIGN KEY ("follower_id") REFERENCES "athlete_profiles" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'follows_following_id_athlete_profiles_id_fk' AND conrelid = 'public.follows'::regclass) THEN
    ALTER TABLE "follows" ADD CONSTRAINT "follows_following_id_athlete_profiles_id_fk" FOREIGN KEY ("following_id") REFERENCES "athlete_profiles" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'match_tables_event_id_events_id_fk' AND conrelid = 'public.match_tables'::regclass) THEN
    ALTER TABLE "match_tables" ADD CONSTRAINT "match_tables_event_id_events_id_fk" FOREIGN KEY ("event_id") REFERENCES "events" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'matches_challenger_id_athlete_profiles_id_fk' AND conrelid = 'public.matches'::regclass) THEN
    ALTER TABLE "matches" ADD CONSTRAINT "matches_challenger_id_athlete_profiles_id_fk" FOREIGN KEY ("challenger_id") REFERENCES "athlete_profiles" ("id") ON DELETE RESTRICT;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'matches_opponent_id_athlete_profiles_id_fk' AND conrelid = 'public.matches'::regclass) THEN
    ALTER TABLE "matches" ADD CONSTRAINT "matches_opponent_id_athlete_profiles_id_fk" FOREIGN KEY ("opponent_id") REFERENCES "athlete_profiles" ("id") ON DELETE RESTRICT;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'matches_referee_id_users_id_fk' AND conrelid = 'public.matches'::regclass) THEN
    ALTER TABLE "matches" ADD CONSTRAINT "matches_referee_id_users_id_fk" FOREIGN KEY ("referee_id") REFERENCES "users" ("id") ON DELETE RESTRICT;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'matches_winner_id_athlete_profiles_id_fk' AND conrelid = 'public.matches'::regclass) THEN
    ALTER TABLE "matches" ADD CONSTRAINT "matches_winner_id_athlete_profiles_id_fk" FOREIGN KEY ("winner_id") REFERENCES "athlete_profiles" ("id") ON DELETE RESTRICT;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'messages_conversation_id_conversations_id_fk' AND conrelid = 'public.messages'::regclass) THEN
    ALTER TABLE "messages" ADD CONSTRAINT "messages_conversation_id_conversations_id_fk" FOREIGN KEY ("conversation_id") REFERENCES "conversations" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'messages_sender_id_users_id_fk' AND conrelid = 'public.messages'::regclass) THEN
    ALTER TABLE "messages" ADD CONSTRAINT "messages_sender_id_users_id_fk" FOREIGN KEY ("sender_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'notifications_user_id_users_id_fk' AND conrelid = 'public.notifications'::regclass) THEN
    ALTER TABLE "notifications" ADD CONSTRAINT "notifications_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'official_weighins_registration_id_event_registrations_id_fk' AND conrelid = 'public.official_weighins'::regclass) THEN
    ALTER TABLE "official_weighins" ADD CONSTRAINT "official_weighins_registration_id_event_registrations_id_fk" FOREIGN KEY ("registration_id") REFERENCES "event_registrations" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'official_weighins_certified_by_users_id_fk' AND conrelid = 'public.official_weighins'::regclass) THEN
    ALTER TABLE "official_weighins" ADD CONSTRAINT "official_weighins_certified_by_users_id_fk" FOREIGN KEY ("certified_by") REFERENCES "users" ("id") ON DELETE RESTRICT;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'pending_actions_user_id_users_id_fk' AND conrelid = 'public.pending_actions'::regclass) THEN
    ALTER TABLE "pending_actions" ADD CONSTRAINT "pending_actions_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'prestige_metrics_athlete_id_athlete_profiles_id_fk' AND conrelid = 'public.prestige_metrics'::regclass) THEN
    ALTER TABLE "prestige_metrics" ADD CONSTRAINT "prestige_metrics_athlete_id_athlete_profiles_id_fk" FOREIGN KEY ("athlete_id") REFERENCES "athlete_profiles" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'ranking_snapshots_athlete_id_athlete_profiles_id_fk' AND conrelid = 'public.ranking_snapshots'::regclass) THEN
    ALTER TABLE "ranking_snapshots" ADD CONSTRAINT "ranking_snapshots_athlete_id_athlete_profiles_id_fk" FOREIGN KEY ("athlete_id") REFERENCES "athlete_profiles" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'sanctions_user_id_users_id_fk' AND conrelid = 'public.sanctions'::regclass) THEN
    ALTER TABLE "sanctions" ADD CONSTRAINT "sanctions_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'sanctions_issued_by_id_users_id_fk' AND conrelid = 'public.sanctions'::regclass) THEN
    ALTER TABLE "sanctions" ADD CONSTRAINT "sanctions_issued_by_id_users_id_fk" FOREIGN KEY ("issued_by_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'team_members_team_id_teams_id_fk' AND conrelid = 'public.team_members'::regclass) THEN
    ALTER TABLE "team_members" ADD CONSTRAINT "team_members_team_id_teams_id_fk" FOREIGN KEY ("team_id") REFERENCES "teams" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'team_members_athlete_id_athlete_profiles_id_fk' AND conrelid = 'public.team_members'::regclass) THEN
    ALTER TABLE "team_members" ADD CONSTRAINT "team_members_athlete_id_athlete_profiles_id_fk" FOREIGN KEY ("athlete_id") REFERENCES "athlete_profiles" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'teams_club_id_athlete_clubs_id_fk' AND conrelid = 'public.teams'::regclass) THEN
    ALTER TABLE "teams" ADD CONSTRAINT "teams_club_id_athlete_clubs_id_fk" FOREIGN KEY ("club_id") REFERENCES "athlete_clubs" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'tournament_matches_bracket_id_brackets_id_fk' AND conrelid = 'public.tournament_matches'::regclass) THEN
    ALTER TABLE "tournament_matches" ADD CONSTRAINT "tournament_matches_bracket_id_brackets_id_fk" FOREIGN KEY ("bracket_id") REFERENCES "brackets" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'tournament_matches_athlete_a_id_athlete_profiles_id_fk' AND conrelid = 'public.tournament_matches'::regclass) THEN
    ALTER TABLE "tournament_matches" ADD CONSTRAINT "tournament_matches_athlete_a_id_athlete_profiles_id_fk" FOREIGN KEY ("athlete_a_id") REFERENCES "athlete_profiles" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'tournament_matches_athlete_b_id_athlete_profiles_id_fk' AND conrelid = 'public.tournament_matches'::regclass) THEN
    ALTER TABLE "tournament_matches" ADD CONSTRAINT "tournament_matches_athlete_b_id_athlete_profiles_id_fk" FOREIGN KEY ("athlete_b_id") REFERENCES "athlete_profiles" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'tournament_matches_winner_id_athlete_profiles_id_fk' AND conrelid = 'public.tournament_matches'::regclass) THEN
    ALTER TABLE "tournament_matches" ADD CONSTRAINT "tournament_matches_winner_id_athlete_profiles_id_fk" FOREIGN KEY ("winner_id") REFERENCES "athlete_profiles" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'tournament_matches_table_id_match_tables_id_fk' AND conrelid = 'public.tournament_matches'::regclass) THEN
    ALTER TABLE "tournament_matches" ADD CONSTRAINT "tournament_matches_table_id_match_tables_id_fk" FOREIGN KEY ("table_id") REFERENCES "match_tables" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'tournament_matches_referee_id_users_id_fk' AND conrelid = 'public.tournament_matches'::regclass) THEN
    ALTER TABLE "tournament_matches" ADD CONSTRAINT "tournament_matches_referee_id_users_id_fk" FOREIGN KEY ("referee_id") REFERENCES "users" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'user_communication_preferences_user_id_users_id_fk' AND conrelid = 'public.user_communication_preferences'::regclass) THEN
    ALTER TABLE "user_communication_preferences" ADD CONSTRAINT "user_communication_preferences_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'user_device_tokens_user_id_users_id_fk' AND conrelid = 'public.user_device_tokens'::regclass) THEN
    ALTER TABLE "user_device_tokens" ADD CONSTRAINT "user_device_tokens_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'user_devices_user_id_users_id_fk' AND conrelid = 'public.user_devices'::regclass) THEN
    ALTER TABLE "user_devices" ADD CONSTRAINT "user_devices_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'user_sessions_user_id_users_id_fk' AND conrelid = 'public.user_sessions'::regclass) THEN
    ALTER TABLE "user_sessions" ADD CONSTRAINT "user_sessions_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'community_posts_athlete_id_athlete_profiles_id_fk' AND conrelid = 'public.community_posts'::regclass) THEN
    ALTER TABLE "community_posts" ADD CONSTRAINT "community_posts_athlete_id_athlete_profiles_id_fk" FOREIGN KEY ("athlete_id") REFERENCES "athlete_profiles" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'community_posts_match_id_matches_id_fk' AND conrelid = 'public.community_posts'::regclass) THEN
    ALTER TABLE "community_posts" ADD CONSTRAINT "community_posts_match_id_matches_id_fk" FOREIGN KEY ("match_id") REFERENCES "matches" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'community_posts_moderated_by_users_id_fk' AND conrelid = 'public.community_posts'::regclass) THEN
    ALTER TABLE "community_posts" ADD CONSTRAINT "community_posts_moderated_by_users_id_fk" FOREIGN KEY ("moderated_by") REFERENCES "users" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'post_comments_post_id_community_posts_id_fk' AND conrelid = 'public.post_comments'::regclass) THEN
    ALTER TABLE "post_comments" ADD CONSTRAINT "post_comments_post_id_community_posts_id_fk" FOREIGN KEY ("post_id") REFERENCES "community_posts" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'post_comments_athlete_id_athlete_profiles_id_fk' AND conrelid = 'public.post_comments'::regclass) THEN
    ALTER TABLE "post_comments" ADD CONSTRAINT "post_comments_athlete_id_athlete_profiles_id_fk" FOREIGN KEY ("athlete_id") REFERENCES "athlete_profiles" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'post_likes_post_id_community_posts_id_fk' AND conrelid = 'public.post_likes'::regclass) THEN
    ALTER TABLE "post_likes" ADD CONSTRAINT "post_likes_post_id_community_posts_id_fk" FOREIGN KEY ("post_id") REFERENCES "community_posts" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'post_likes_athlete_id_athlete_profiles_id_fk' AND conrelid = 'public.post_likes'::regclass) THEN
    ALTER TABLE "post_likes" ADD CONSTRAINT "post_likes_athlete_id_athlete_profiles_id_fk" FOREIGN KEY ("athlete_id") REFERENCES "athlete_profiles" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'payments_event_registration_id_event_registrations_id_fk' AND conrelid = 'public.payments'::regclass) THEN
    ALTER TABLE "payments" ADD CONSTRAINT "payments_event_registration_id_event_registrations_id_fk" FOREIGN KEY ("event_registration_id") REFERENCES "event_registrations" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'blocked_users_blocker_id_athlete_profiles_id_fk' AND conrelid = 'public.blocked_users'::regclass) THEN
    ALTER TABLE "blocked_users" ADD CONSTRAINT "blocked_users_blocker_id_athlete_profiles_id_fk" FOREIGN KEY ("blocker_id") REFERENCES "athlete_profiles" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'blocked_users_blocked_id_athlete_profiles_id_fk' AND conrelid = 'public.blocked_users'::regclass) THEN
    ALTER TABLE "blocked_users" ADD CONSTRAINT "blocked_users_blocked_id_athlete_profiles_id_fk" FOREIGN KEY ("blocked_id") REFERENCES "athlete_profiles" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'informal_event_participants_informal_event_id_informal_events_id_fk' AND conrelid = 'public.informal_event_participants'::regclass) THEN
    ALTER TABLE "informal_event_participants" ADD CONSTRAINT "informal_event_participants_informal_event_id_informal_events_id_fk" FOREIGN KEY ("informal_event_id") REFERENCES "informal_events" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'informal_event_participants_user_id_users_id_fk' AND conrelid = 'public.informal_event_participants'::regclass) THEN
    ALTER TABLE "informal_event_participants" ADD CONSTRAINT "informal_event_participants_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'informal_events_created_by_user_id_users_id_fk' AND conrelid = 'public.informal_events'::regclass) THEN
    ALTER TABLE "informal_events" ADD CONSTRAINT "informal_events_created_by_user_id_users_id_fk" FOREIGN KEY ("created_by_user_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'referee_certifications_user_id_users_id_fk' AND conrelid = 'public.referee_certifications'::regclass) THEN
    ALTER TABLE "referee_certifications" ADD CONSTRAINT "referee_certifications_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'referee_certifications_issuing_organization_id_organizations_id_fk' AND conrelid = 'public.referee_certifications'::regclass) THEN
    ALTER TABLE "referee_certifications" ADD CONSTRAINT "referee_certifications_issuing_organization_id_organizations_id_fk" FOREIGN KEY ("issuing_organization_id") REFERENCES "organizations" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'referee_certifications_issued_by_user_id_users_id_fk' AND conrelid = 'public.referee_certifications'::regclass) THEN
    ALTER TABLE "referee_certifications" ADD CONSTRAINT "referee_certifications_issued_by_user_id_users_id_fk" FOREIGN KEY ("issued_by_user_id") REFERENCES "users" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'talent_nominations_nominated_by_user_id_users_id_fk' AND conrelid = 'public.talent_nominations'::regclass) THEN
    ALTER TABLE "talent_nominations" ADD CONSTRAINT "talent_nominations_nominated_by_user_id_users_id_fk" FOREIGN KEY ("nominated_by_user_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'venue_partners_owner_user_id_users_id_fk' AND conrelid = 'public.venue_partners'::regclass) THEN
    ALTER TABLE "venue_partners" ADD CONSTRAINT "venue_partners_owner_user_id_users_id_fk" FOREIGN KEY ("owner_user_id") REFERENCES "users" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'ticket_types_event_id_events_id_fk' AND conrelid = 'public.ticket_types'::regclass) THEN
    ALTER TABLE "ticket_types" ADD CONSTRAINT "ticket_types_event_id_events_id_fk" FOREIGN KEY ("event_id") REFERENCES "events"("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'tickets_ticket_type_id_ticket_types_id_fk' AND conrelid = 'public.tickets'::regclass) THEN
    ALTER TABLE "tickets" ADD CONSTRAINT "tickets_ticket_type_id_ticket_types_id_fk" FOREIGN KEY ("ticket_type_id") REFERENCES "ticket_types"("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'tickets_purchaser_user_id_users_id_fk' AND conrelid = 'public.tickets'::regclass) THEN
    ALTER TABLE "tickets" ADD CONSTRAINT "tickets_purchaser_user_id_users_id_fk" FOREIGN KEY ("purchaser_user_id") REFERENCES "users"("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'auth_tokens_user_id_users_id_fk' AND conrelid = 'public.auth_tokens'::regclass) THEN
    ALTER TABLE "auth_tokens" ADD CONSTRAINT "auth_tokens_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'sync_tombstones_owner_user_id_users_id_fk' AND conrelid = 'public.sync_tombstones'::regclass) THEN
    ALTER TABLE "sync_tombstones" ADD CONSTRAINT "sync_tombstones_owner_user_id_users_id_fk" FOREIGN KEY ("owner_user_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'user_role_grants_user_id_users_id_fk' AND conrelid = 'public.user_role_grants'::regclass) THEN
    ALTER TABLE "user_role_grants" ADD CONSTRAINT "user_role_grants_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'user_role_grants_granted_by_users_id_fk' AND conrelid = 'public.user_role_grants'::regclass) THEN
    ALTER TABLE "user_role_grants" ADD CONSTRAINT "user_role_grants_granted_by_users_id_fk" FOREIGN KEY ("granted_by") REFERENCES "users" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'role_applications_user_id_users_id_fk' AND conrelid = 'public.role_applications'::regclass) THEN
    ALTER TABLE "role_applications" ADD CONSTRAINT "role_applications_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'role_applications_reviewer_id_users_id_fk' AND conrelid = 'public.role_applications'::regclass) THEN
    ALTER TABLE "role_applications" ADD CONSTRAINT "role_applications_reviewer_id_users_id_fk" FOREIGN KEY ("reviewer_id") REFERENCES "users" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'role_applications_target_organization_id_organizations_id_fk' AND conrelid = 'public.role_applications'::regclass) THEN
    ALTER TABLE "role_applications" ADD CONSTRAINT "role_applications_target_organization_id_organizations_id_fk" FOREIGN KEY ("target_organization_id") REFERENCES "organizations" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'tournament_table_queue_table_id_match_tables_id_fk' AND conrelid = 'public.tournament_table_queue'::regclass) THEN
    ALTER TABLE "tournament_table_queue" ADD CONSTRAINT "tournament_table_queue_table_id_match_tables_id_fk" FOREIGN KEY ("table_id") REFERENCES "match_tables" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'tournament_table_queue_match_id_tournament_matches_id_fk' AND conrelid = 'public.tournament_table_queue'::regclass) THEN
    ALTER TABLE "tournament_table_queue" ADD CONSTRAINT "tournament_table_queue_match_id_tournament_matches_id_fk" FOREIGN KEY ("match_id") REFERENCES "tournament_matches" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'support_tickets_user_id_users_id_fk' AND conrelid = 'public.support_tickets'::regclass) THEN
    ALTER TABLE "support_tickets" ADD CONSTRAINT "support_tickets_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'support_tickets_assigned_agent_id_users_id_fk' AND conrelid = 'public.support_tickets'::regclass) THEN
    ALTER TABLE "support_tickets" ADD CONSTRAINT "support_tickets_assigned_agent_id_users_id_fk" FOREIGN KEY ("assigned_agent_id") REFERENCES "users" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'support_tickets_resolved_by_id_users_id_fk' AND conrelid = 'public.support_tickets'::regclass) THEN
    ALTER TABLE "support_tickets" ADD CONSTRAINT "support_tickets_resolved_by_id_users_id_fk" FOREIGN KEY ("resolved_by_id") REFERENCES "users" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'support_ticket_messages_ticket_id_support_tickets_id_fk' AND conrelid = 'public.support_ticket_messages'::regclass) THEN
    ALTER TABLE "support_ticket_messages" ADD CONSTRAINT "support_ticket_messages_ticket_id_support_tickets_id_fk" FOREIGN KEY ("ticket_id") REFERENCES "support_tickets" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'support_ticket_messages_sender_id_users_id_fk' AND conrelid = 'public.support_ticket_messages'::regclass) THEN
    ALTER TABLE "support_ticket_messages" ADD CONSTRAINT "support_ticket_messages_sender_id_users_id_fk" FOREIGN KEY ("sender_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'sparring_invites_sender_team_id_teams_id_fk' AND conrelid = 'public.sparring_invites'::regclass) THEN
    ALTER TABLE "sparring_invites" ADD CONSTRAINT "sparring_invites_sender_team_id_teams_id_fk" FOREIGN KEY ("sender_team_id") REFERENCES "teams" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'sparring_invites_recipient_team_id_teams_id_fk' AND conrelid = 'public.sparring_invites'::regclass) THEN
    ALTER TABLE "sparring_invites" ADD CONSTRAINT "sparring_invites_recipient_team_id_teams_id_fk" FOREIGN KEY ("recipient_team_id") REFERENCES "teams" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'sparring_invites_creator_id_users_id_fk' AND conrelid = 'public.sparring_invites'::regclass) THEN
    ALTER TABLE "sparring_invites" ADD CONSTRAINT "sparring_invites_creator_id_users_id_fk" FOREIGN KEY ("creator_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'sparring_invites_responder_id_users_id_fk' AND conrelid = 'public.sparring_invites'::regclass) THEN
    ALTER TABLE "sparring_invites" ADD CONSTRAINT "sparring_invites_responder_id_users_id_fk" FOREIGN KEY ("responder_id") REFERENCES "users" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'team_challenges_challenger_team_id_teams_id_fk' AND conrelid = 'public.team_challenges'::regclass) THEN
    ALTER TABLE "team_challenges" ADD CONSTRAINT "team_challenges_challenger_team_id_teams_id_fk" FOREIGN KEY ("challenger_team_id") REFERENCES "teams" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'team_challenges_opponent_team_id_teams_id_fk' AND conrelid = 'public.team_challenges'::regclass) THEN
    ALTER TABLE "team_challenges" ADD CONSTRAINT "team_challenges_opponent_team_id_teams_id_fk" FOREIGN KEY ("opponent_team_id") REFERENCES "teams" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'team_challenges_created_by_user_id_users_id_fk' AND conrelid = 'public.team_challenges'::regclass) THEN
    ALTER TABLE "team_challenges" ADD CONSTRAINT "team_challenges_created_by_user_id_users_id_fk" FOREIGN KEY ("created_by_user_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'team_challenges_referee_user_id_users_id_fk' AND conrelid = 'public.team_challenges'::regclass) THEN
    ALTER TABLE "team_challenges" ADD CONSTRAINT "team_challenges_referee_user_id_users_id_fk" FOREIGN KEY ("referee_user_id") REFERENCES "users" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'team_challenges_schedule_proposed_by_team_id_teams_id_fk' AND conrelid = 'public.team_challenges'::regclass) THEN
    ALTER TABLE "team_challenges" ADD CONSTRAINT "team_challenges_schedule_proposed_by_team_id_teams_id_fk" FOREIGN KEY ("schedule_proposed_by_team_id") REFERENCES "teams" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'team_challenges_counter_proposed_by_team_id_teams_id_fk' AND conrelid = 'public.team_challenges'::regclass) THEN
    ALTER TABLE "team_challenges" ADD CONSTRAINT "team_challenges_counter_proposed_by_team_id_teams_id_fk" FOREIGN KEY ("counter_proposed_by_team_id") REFERENCES "teams" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'team_challenges_scorecard_submitted_by_team_id_teams_id_fk' AND conrelid = 'public.team_challenges'::regclass) THEN
    ALTER TABLE "team_challenges" ADD CONSTRAINT "team_challenges_scorecard_submitted_by_team_id_teams_id_fk" FOREIGN KEY ("scorecard_submitted_by_team_id") REFERENCES "teams" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'team_challenges_winner_team_id_teams_id_fk' AND conrelid = 'public.team_challenges'::regclass) THEN
    ALTER TABLE "team_challenges" ADD CONSTRAINT "team_challenges_winner_team_id_teams_id_fk" FOREIGN KEY ("winner_team_id") REFERENCES "teams" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'team_challenge_bouts_challenge_id_team_challenges_id_fk' AND conrelid = 'public.team_challenge_bouts'::regclass) THEN
    ALTER TABLE "team_challenge_bouts" ADD CONSTRAINT "team_challenge_bouts_challenge_id_team_challenges_id_fk" FOREIGN KEY ("challenge_id") REFERENCES "team_challenges" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'team_challenge_bouts_challenger_athlete_id_athlete_profiles_id_fk' AND conrelid = 'public.team_challenge_bouts'::regclass) THEN
    ALTER TABLE "team_challenge_bouts" ADD CONSTRAINT "team_challenge_bouts_challenger_athlete_id_athlete_profiles_id_fk" FOREIGN KEY ("challenger_athlete_id") REFERENCES "athlete_profiles" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'team_challenge_bouts_opponent_athlete_id_athlete_profiles_id_fk' AND conrelid = 'public.team_challenge_bouts'::regclass) THEN
    ALTER TABLE "team_challenge_bouts" ADD CONSTRAINT "team_challenge_bouts_opponent_athlete_id_athlete_profiles_id_fk" FOREIGN KEY ("opponent_athlete_id") REFERENCES "athlete_profiles" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'team_challenge_bouts_winner_athlete_id_athlete_profiles_id_fk' AND conrelid = 'public.team_challenge_bouts'::regclass) THEN
    ALTER TABLE "team_challenge_bouts" ADD CONSTRAINT "team_challenge_bouts_winner_athlete_id_athlete_profiles_id_fk" FOREIGN KEY ("winner_athlete_id") REFERENCES "athlete_profiles" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'team_challenge_bouts_match_id_matches_id_fk' AND conrelid = 'public.team_challenge_bouts'::regclass) THEN
    ALTER TABLE "team_challenge_bouts" ADD CONSTRAINT "team_challenge_bouts_match_id_matches_id_fk" FOREIGN KEY ("match_id") REFERENCES "matches" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'phone_otp_challenges_user_id_users_id_fk' AND conrelid = 'public.phone_otp_challenges'::regclass) THEN
    ALTER TABLE "phone_otp_challenges" ADD CONSTRAINT "phone_otp_challenges_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "users" ("id") ;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'user_device_bindings_user_id_users_id_fk' AND conrelid = 'public.user_device_bindings'::regclass) THEN
    ALTER TABLE "user_device_bindings" ADD CONSTRAINT "user_device_bindings_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "users" ("id") ;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'athlete_biometric_history_athlete_id_users_id_fk' AND conrelid = 'public.athlete_biometric_history'::regclass) THEN
    ALTER TABLE "athlete_biometric_history" ADD CONSTRAINT "athlete_biometric_history_athlete_id_users_id_fk" FOREIGN KEY ("athlete_id") REFERENCES "users" ("id") ;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'athlete_biometric_history_updated_by_users_id_fk' AND conrelid = 'public.athlete_biometric_history'::regclass) THEN
    ALTER TABLE "athlete_biometric_history" ADD CONSTRAINT "athlete_biometric_history_updated_by_users_id_fk" FOREIGN KEY ("updated_by") REFERENCES "users" ("id") ;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'athlete_biometric_history_verified_by_official_id_users_id_fk' AND conrelid = 'public.athlete_biometric_history'::regclass) THEN
    ALTER TABLE "athlete_biometric_history" ADD CONSTRAINT "athlete_biometric_history_verified_by_official_id_users_id_fk" FOREIGN KEY ("verified_by_official_id") REFERENCES "users" ("id") ;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'manual_payment_submissions_event_id_events_id_fk' AND conrelid = 'public.manual_payment_submissions'::regclass) THEN
    ALTER TABLE "manual_payment_submissions" ADD CONSTRAINT "manual_payment_submissions_event_id_events_id_fk" FOREIGN KEY ("event_id") REFERENCES "events" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'manual_payment_submissions_organization_id_organizations_id_fk' AND conrelid = 'public.manual_payment_submissions'::regclass) THEN
    ALTER TABLE "manual_payment_submissions" ADD CONSTRAINT "manual_payment_submissions_organization_id_organizations_id_fk" FOREIGN KEY ("organization_id") REFERENCES "organizations" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'manual_payment_submissions_registration_id_event_registrations_id_fk' AND conrelid = 'public.manual_payment_submissions'::regclass) THEN
    ALTER TABLE "manual_payment_submissions" ADD CONSTRAINT "manual_payment_submissions_registration_id_event_registrations_id_fk" FOREIGN KEY ("registration_id") REFERENCES "event_registrations" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'manual_payment_submissions_athlete_id_athlete_profiles_id_fk' AND conrelid = 'public.manual_payment_submissions'::regclass) THEN
    ALTER TABLE "manual_payment_submissions" ADD CONSTRAINT "manual_payment_submissions_athlete_id_athlete_profiles_id_fk" FOREIGN KEY ("athlete_id") REFERENCES "athlete_profiles" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'manual_payment_submissions_user_id_users_id_fk' AND conrelid = 'public.manual_payment_submissions'::regclass) THEN
    ALTER TABLE "manual_payment_submissions" ADD CONSTRAINT "manual_payment_submissions_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "users" ("id") ON DELETE CASCADE;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'manual_payment_submissions_reviewed_by_user_id_users_id_fk' AND conrelid = 'public.manual_payment_submissions'::regclass) THEN
    ALTER TABLE "manual_payment_submissions" ADD CONSTRAINT "manual_payment_submissions_reviewed_by_user_id_users_id_fk" FOREIGN KEY ("reviewed_by_user_id") REFERENCES "users" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'manual_payment_submissions_cash_collected_by_user_id_users_id_fk' AND conrelid = 'public.manual_payment_submissions'::regclass) THEN
    ALTER TABLE "manual_payment_submissions" ADD CONSTRAINT "manual_payment_submissions_cash_collected_by_user_id_users_id_fk" FOREIGN KEY ("cash_collected_by_user_id") REFERENCES "users" ("id") ON DELETE SET NULL;
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'official_certificates_event_id_events_id_fk' AND conrelid = 'public.official_certificates'::regclass) THEN
    ALTER TABLE "official_certificates" ADD CONSTRAINT "official_certificates_event_id_events_id_fk" FOREIGN KEY ("event_id") REFERENCES "events" ("id");
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'official_certificates_recipient_user_id_users_id_fk' AND conrelid = 'public.official_certificates'::regclass) THEN
    ALTER TABLE "official_certificates" ADD CONSTRAINT "official_certificates_recipient_user_id_users_id_fk" FOREIGN KEY ("recipient_user_id") REFERENCES "users" ("id");
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'official_certificates_issuer_user_id_users_id_fk' AND conrelid = 'public.official_certificates'::regclass) THEN
    ALTER TABLE "official_certificates" ADD CONSTRAINT "official_certificates_issuer_user_id_users_id_fk" FOREIGN KEY ("issuer_user_id") REFERENCES "users" ("id");
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'radar_beacons_user_id_users_id_fk' AND conrelid = 'public.radar_beacons'::regclass) THEN
    ALTER TABLE "radar_beacons" ADD CONSTRAINT "radar_beacons_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "users" ("id");
  END IF;
END $$;

-- ===== S4: indexes (verbatim from migration chain) =====
CREATE INDEX IF NOT EXISTS "idx_biometrics_athlete" ON "athlete_biometrics" ("athlete_id");
CREATE INDEX IF NOT EXISTS "idx_clubs_name" ON "athlete_clubs" ("name");
CREATE INDEX IF NOT EXISTS "idx_clubs_city" ON "athlete_clubs" ("city");
CREATE INDEX IF NOT EXISTS "idx_clubs_province" ON "athlete_clubs" ("province");
CREATE INDEX IF NOT EXISTS "idx_documents_athlete" ON "athlete_documents" ("athlete_id");
CREATE INDEX IF NOT EXISTS "idx_measurements_athlete" ON "athlete_measurements" ("athlete_id");
CREATE INDEX IF NOT EXISTS "idx_profile_history_athlete" ON "athlete_profile_history" ("athlete_id");
CREATE INDEX IF NOT EXISTS "idx_profiles_user" ON "athlete_profiles" ("user_id");
CREATE INDEX IF NOT EXISTS "idx_profiles_display_name" ON "athlete_profiles" ("display_name");
CREATE INDEX IF NOT EXISTS "idx_profiles_province" ON "athlete_profiles" ("province");
CREATE INDEX IF NOT EXISTS "idx_profiles_city" ON "athlete_profiles" ("city");
CREATE INDEX IF NOT EXISTS "idx_profiles_club" ON "athlete_profiles" ("club_id");
CREATE INDEX IF NOT EXISTS "idx_profiles_gender" ON "athlete_profiles" ("gender");
CREATE INDEX IF NOT EXISTS "idx_profiles_weight_class" ON "athlete_profiles" ("weight_class");
CREATE INDEX IF NOT EXISTS "idx_profiles_is_deleted" ON "athlete_profiles" ("is_deleted");
CREATE INDEX IF NOT EXISTS "idx_profiles_left_elo" ON "athlete_profiles" ("left_arm_elo");
CREATE INDEX IF NOT EXISTS "idx_profiles_right_elo" ON "athlete_profiles" ("right_arm_elo");
CREATE INDEX IF NOT EXISTS "idx_social_links_athlete" ON "athlete_social_links" ("athlete_id");
CREATE INDEX IF NOT EXISTS "idx_verifications_athlete" ON "athlete_verifications" ("athlete_id");
CREATE INDEX IF NOT EXISTS "idx_verifications_status" ON "athlete_verifications" ("status");
CREATE INDEX IF NOT EXISTS "idx_bracket_seeds_bracket_athlete" ON "bracket_seeds" ("bracket_id","athlete_id");
CREATE INDEX IF NOT EXISTS "idx_elo_ledger_athlete" ON "elo_ledger" ("athlete_id","created_at");
CREATE INDEX IF NOT EXISTS "idx_event_registrations_event_athlete" ON "event_registrations" ("event_id","athlete_id");
CREATE UNIQUE INDEX IF NOT EXISTS "idx_follows_follower_following" ON "follows" ("follower_id","following_id");
CREATE INDEX IF NOT EXISTS "idx_follows_follower" ON "follows" ("follower_id");
CREATE INDEX IF NOT EXISTS "idx_follows_following" ON "follows" ("following_id");
CREATE INDEX IF NOT EXISTS "idx_matches_athletes" ON "matches" ("challenger_id","opponent_id");
CREATE INDEX IF NOT EXISTS "idx_matches_status" ON "matches" ("status");
CREATE INDEX IF NOT EXISTS "idx_ranking_snapshots_athlete" ON "ranking_snapshots" ("athlete_id");
CREATE INDEX IF NOT EXISTS "idx_ranking_snapshots_date" ON "ranking_snapshots" ("snapshot_date");
CREATE INDEX IF NOT EXISTS "idx_ranking_snapshots_arm_div_wt" ON "ranking_snapshots" ("arm","division","weight_class");
CREATE UNIQUE INDEX IF NOT EXISTS "idx_team_members_team_athlete" ON "team_members" ("team_id","athlete_id");
CREATE INDEX IF NOT EXISTS "idx_team_members_team" ON "team_members" ("team_id");
CREATE INDEX IF NOT EXISTS "idx_team_members_athlete" ON "team_members" ("athlete_id");
CREATE INDEX IF NOT EXISTS "idx_teams_name" ON "teams" ("name");
CREATE INDEX IF NOT EXISTS "idx_teams_club" ON "teams" ("club_id");
CREATE INDEX IF NOT EXISTS "idx_user_devices_user" ON "user_devices" ("user_id");
CREATE INDEX IF NOT EXISTS "idx_user_devices_device_id" ON "user_devices" ("device_id");
CREATE INDEX IF NOT EXISTS "idx_community_posts_athlete" ON "community_posts" ("athlete_id");
CREATE INDEX IF NOT EXISTS "idx_community_posts_created_at" ON "community_posts" ("created_at");
CREATE INDEX IF NOT EXISTS "idx_post_comments_post" ON "post_comments" ("post_id");
CREATE INDEX IF NOT EXISTS "idx_post_comments_athlete" ON "post_comments" ("athlete_id");
CREATE UNIQUE INDEX IF NOT EXISTS "idx_post_likes_post_athlete" ON "post_likes" ("post_id","athlete_id");
CREATE INDEX IF NOT EXISTS "idx_post_likes_post" ON "post_likes" ("post_id");
CREATE INDEX IF NOT EXISTS "idx_post_likes_athlete" ON "post_likes" ("athlete_id");
CREATE INDEX IF NOT EXISTS "idx_community_posts_status_created_at" ON "community_posts" ("moderation_status","created_at");
CREATE UNIQUE INDEX IF NOT EXISTS "idx_event_regs_event_athlete_not_rejected" ON "event_registrations" ("event_id","athlete_id");
CREATE UNIQUE INDEX IF NOT EXISTS "idx_blocked_users_blocker_blocked" ON "blocked_users" ("blocker_id","blocked_id");
CREATE INDEX IF NOT EXISTS "idx_blocked_users_blocker" ON "blocked_users" ("blocker_id");
CREATE INDEX IF NOT EXISTS "idx_blocked_users_blocked" ON "blocked_users" ("blocked_id");
CREATE UNIQUE INDEX IF NOT EXISTS "idx_informal_event_parts_event_user" ON "informal_event_participants" ("informal_event_id","user_id");
CREATE INDEX IF NOT EXISTS "idx_informal_event_parts_event" ON "informal_event_participants" ("informal_event_id");
CREATE INDEX IF NOT EXISTS "idx_informal_event_parts_user" ON "informal_event_participants" ("user_id");
CREATE INDEX IF NOT EXISTS "idx_informal_events_creator" ON "informal_events" ("created_by_user_id");
CREATE INDEX IF NOT EXISTS "idx_informal_events_city" ON "informal_events" ("city");
CREATE INDEX IF NOT EXISTS "idx_ref_certs_user" ON "referee_certifications" ("user_id");
CREATE INDEX IF NOT EXISTS "idx_ref_certs_status" ON "referee_certifications" ("status");
CREATE INDEX IF NOT EXISTS "idx_talent_noms_nominator" ON "talent_nominations" ("nominated_by_user_id");
CREATE INDEX IF NOT EXISTS "idx_talent_noms_status" ON "talent_nominations" ("status");
CREATE INDEX IF NOT EXISTS "idx_venue_partners_owner" ON "venue_partners" ("owner_user_id");
CREATE INDEX IF NOT EXISTS "idx_venue_partners_city" ON "venue_partners" ("city");
CREATE INDEX IF NOT EXISTS "idx_venue_partners_province" ON "venue_partners" ("province");
CREATE INDEX IF NOT EXISTS "idx_ticket_types_event" ON "ticket_types" ("event_id");
CREATE INDEX IF NOT EXISTS "idx_tickets_type" ON "tickets" ("ticket_type_id");
CREATE INDEX IF NOT EXISTS "idx_tickets_purchaser" ON "tickets" ("purchaser_user_id");
CREATE INDEX IF NOT EXISTS "idx_tickets_stripe" ON "tickets" ("stripe_payment_intent_id");
CREATE INDEX IF NOT EXISTS "idx_scheduled_jobs_status" ON "scheduled_jobs" ("status");
CREATE INDEX IF NOT EXISTS "idx_scheduled_jobs_type" ON "scheduled_jobs" ("job_type");
CREATE INDEX IF NOT EXISTS "idx_scheduled_jobs_scheduled_for" ON "scheduled_jobs" ("scheduled_for");
CREATE UNIQUE INDEX IF NOT EXISTS "idx_auth_tokens_token_hash" ON "auth_tokens" ("token_hash");
CREATE INDEX IF NOT EXISTS "idx_auth_tokens_user_id_type" ON "auth_tokens" ("user_id","token_type");
CREATE INDEX IF NOT EXISTS "idx_tombstones_owner_deleted" ON "sync_tombstones" ("owner_user_id","deleted_at");
CREATE INDEX IF NOT EXISTS "idx_tombstones_table_record" ON "sync_tombstones" ("table_name","record_id");
CREATE INDEX IF NOT EXISTS "idx_matches_updated_at" ON "matches" ("updated_at");
CREATE UNIQUE INDEX IF NOT EXISTS "idx_elo_ledger_match_athlete" ON "elo_ledger" ("match_id","athlete_id");
CREATE INDEX IF NOT EXISTS "idx_disputes_province" ON "disputes" ("province");
CREATE INDEX IF NOT EXISTS "idx_sanctions_province" ON "sanctions" ("province");
CREATE INDEX IF NOT EXISTS "idx_users_province" ON "users" ("province");
CREATE INDEX IF NOT EXISTS "idx_matches_province" ON "matches" ("province");
CREATE INDEX IF NOT EXISTS "idx_tournament_matches_province" ON "tournament_matches" ("province");
CREATE INDEX IF NOT EXISTS "idx_matches_opponent_status" ON "matches" ("opponent_id", "status");
CREATE INDEX IF NOT EXISTS "idx_matches_challenger_status" ON "matches" ("challenger_id", "status");
CREATE INDEX IF NOT EXISTS "idx_matches_status_verified" ON "matches" ("status", "verified_at" DESC);
CREATE INDEX IF NOT EXISTS "idx_matches_referee" ON "matches" ("referee_id");
CREATE INDEX IF NOT EXISTS "idx_tournament_matches_bracket" ON "tournament_matches" ("bracket_id");
CREATE INDEX IF NOT EXISTS "idx_tournament_matches_bracket_status" ON "tournament_matches" ("bracket_id", "status");
CREATE INDEX IF NOT EXISTS "idx_tournament_matches_table" ON "tournament_matches" ("table_id");
CREATE INDEX IF NOT EXISTS "idx_tournament_matches_referee" ON "tournament_matches" ("referee_id");
CREATE INDEX IF NOT EXISTS "idx_tournament_matches_athletes" ON "tournament_matches" ("athlete_a_id", "athlete_b_id");
CREATE INDEX IF NOT EXISTS "idx_events_status_start_date" ON "events" ("status", "start_date" DESC);
CREATE INDEX IF NOT EXISTS "idx_events_province" ON "events" ("province");
CREATE INDEX IF NOT EXISTS "idx_events_organizer" ON "events" ("organizer_id");
CREATE INDEX IF NOT EXISTS "idx_event_registrations_athlete" ON "event_registrations" ("athlete_id");
CREATE INDEX IF NOT EXISTS "idx_event_registrations_status" ON "event_registrations" ("status");
CREATE INDEX IF NOT EXISTS "idx_event_registrations_seeding" ON "event_registrations" ("event_id", "division", "weight_class", "arm", "status");
CREATE INDEX IF NOT EXISTS "idx_brackets_event" ON "brackets" ("event_id");
CREATE INDEX IF NOT EXISTS "idx_official_weighins_registration" ON "official_weighins" ("registration_id");
CREATE INDEX IF NOT EXISTS "idx_athlete_profiles_leaderboard_left" ON "athlete_profiles" ("is_deleted", "left_arm_elo" DESC);
CREATE INDEX IF NOT EXISTS "idx_athlete_profiles_leaderboard_right" ON "athlete_profiles" ("is_deleted", "right_arm_elo" DESC);
CREATE INDEX IF NOT EXISTS "idx_disputes_creator" ON "disputes" ("creator_id", "created_at" DESC);
CREATE INDEX IF NOT EXISTS "idx_disputes_status" ON "disputes" ("status");
CREATE INDEX IF NOT EXISTS "idx_users_role" ON "users" ("role");
CREATE UNIQUE INDEX IF NOT EXISTS "idx_user_role_grants_user_role" ON "user_role_grants" ("user_id", "role");
CREATE INDEX IF NOT EXISTS "idx_user_role_grants_user_status" ON "user_role_grants" ("user_id", "status");
CREATE INDEX IF NOT EXISTS "idx_role_applications_user_role_status" ON "role_applications" ("user_id", "role", "status");
CREATE INDEX IF NOT EXISTS "idx_role_applications_status" ON "role_applications" ("status");
CREATE INDEX IF NOT EXISTS "idx_match_tables_event_id" ON "match_tables" ("event_id");
CREATE UNIQUE INDEX IF NOT EXISTS "idx_tournament_table_queue_match_id" ON "tournament_table_queue" ("match_id");
CREATE UNIQUE INDEX IF NOT EXISTS "idx_tournament_table_queue_table_position" ON "tournament_table_queue" ("table_id", "position");
CREATE INDEX IF NOT EXISTS "idx_tournament_table_queue_table_id" ON "tournament_table_queue" ("table_id");
CREATE INDEX IF NOT EXISTS "idx_support_tickets_user" ON "support_tickets" ("user_id");
CREATE INDEX IF NOT EXISTS "idx_support_tickets_agent" ON "support_tickets" ("assigned_agent_id");
CREATE INDEX IF NOT EXISTS "idx_support_tickets_status" ON "support_tickets" ("status");
CREATE INDEX IF NOT EXISTS "idx_support_tickets_created_at" ON "support_tickets" ("created_at");
CREATE INDEX IF NOT EXISTS "idx_support_ticket_messages_ticket" ON "support_ticket_messages" ("ticket_id");
CREATE INDEX IF NOT EXISTS "idx_support_ticket_messages_sender" ON "support_ticket_messages" ("sender_id");
CREATE INDEX IF NOT EXISTS "idx_sparring_invites_sender_team" ON "sparring_invites" ("sender_team_id");
CREATE INDEX IF NOT EXISTS "idx_sparring_invites_recipient_team" ON "sparring_invites" ("recipient_team_id");
CREATE INDEX IF NOT EXISTS "idx_sparring_invites_status" ON "sparring_invites" ("status");
CREATE INDEX IF NOT EXISTS "idx_disputes_match_id" ON "disputes" ("match_id");
CREATE INDEX IF NOT EXISTS "idx_referee_certifications_org_id" ON "referee_certifications" ("issuing_organization_id");
CREATE INDEX IF NOT EXISTS "idx_referee_certifications_athlete_id" ON "referee_certifications" ("athlete_id");
CREATE INDEX IF NOT EXISTS "idx_role_applications_target_org_status" ON "role_applications" ("target_organization_id", "status");
CREATE UNIQUE INDEX IF NOT EXISTS idx_users_profile_qr_code ON users(profile_qr_code);
CREATE INDEX IF NOT EXISTS idx_athlete_profiles_profile_qr_code ON athlete_profiles(profile_qr_code);
CREATE INDEX IF NOT EXISTS idx_event_registrations_profile_qr_code ON event_registrations(profile_qr_code);
CREATE UNIQUE INDEX IF NOT EXISTS "idx_matches_idempotency_key_partial" ON "matches" ("idempotency_key") WHERE "idempotency_key" IS NOT NULL;
CREATE INDEX IF NOT EXISTS "idx_matches_pair_fingerprint_created_at" ON "matches" ("pair_fingerprint", "created_at" DESC);
CREATE INDEX IF NOT EXISTS "idx_matches_match_context" ON "matches" ("match_context");
CREATE INDEX IF NOT EXISTS "idx_matches_tournament_id" ON "matches" ("tournament_id");
CREATE INDEX IF NOT EXISTS "idx_matches_overrides_match_id" ON "matches" ("overrides_match_id");
CREATE INDEX IF NOT EXISTS "idx_matches_superseded_by_match_id" ON "matches" ("superseded_by_match_id");
CREATE UNIQUE INDEX IF NOT EXISTS "idx_matches_active_tournament_bout" ON "matches" ("tournament_id", "tournament_bout_id") WHERE "tournament_id" IS NOT NULL AND "tournament_bout_id" IS NOT NULL AND "status" NOT IN ('OVERRIDDEN', 'VOID', 'VOIDED');
CREATE UNIQUE INDEX IF NOT EXISTS "idx_matches_active_tournament_round_pair" ON "matches" ("tournament_id", "division_key", "round_number", "pair_fingerprint") WHERE "tournament_id" IS NOT NULL AND "division_key" IS NOT NULL AND "round_number" IS NOT NULL AND "pair_fingerprint" IS NOT NULL AND "status" NOT IN ('OVERRIDDEN', 'VOID', 'VOIDED');
CREATE UNIQUE INDEX IF NOT EXISTS "idx_matches_active_team_challenge_bout" ON "matches" ("team_challenge_bout_id") WHERE "team_challenge_bout_id" IS NOT NULL AND "status" NOT IN ('OVERRIDDEN', 'VOID', 'VOIDED');
CREATE INDEX IF NOT EXISTS "idx_team_challenges_challenger_team" ON "team_challenges" ("challenger_team_id", "status");
CREATE INDEX IF NOT EXISTS "idx_team_challenges_opponent_team" ON "team_challenges" ("opponent_team_id", "status");
CREATE INDEX IF NOT EXISTS "idx_team_challenges_referee" ON "team_challenges" ("referee_user_id", "referee_status");
CREATE INDEX IF NOT EXISTS "idx_team_challenge_bouts_challenge" ON "team_challenge_bouts" ("challenge_id", "bout_order");
CREATE INDEX IF NOT EXISTS "idx_users_phone_hash" ON "users" ("phone_number_hash");
CREATE UNIQUE INDEX IF NOT EXISTS "idx_users_verified_phone_unique" ON "users" ("phone_number_hash") WHERE "phone_verification_status" = 'VERIFIED' AND "is_active" = true AND "phone_number_hash" IS NOT NULL;
CREATE INDEX IF NOT EXISTS "idx_phone_otp_challenges_phone_hash" ON "phone_otp_challenges" ("phone_hash");
CREATE INDEX IF NOT EXISTS "idx_phone_otp_challenges_user_id" ON "phone_otp_challenges" ("user_id");
CREATE INDEX IF NOT EXISTS "idx_phone_otp_challenges_expires_at" ON "phone_otp_challenges" ("expires_at");
CREATE UNIQUE INDEX IF NOT EXISTS "idx_user_device_bindings_user_install" ON "user_device_bindings" ("user_id", "install_id");
CREATE INDEX IF NOT EXISTS "idx_user_device_bindings_install_id" ON "user_device_bindings" ("install_id");
CREATE UNIQUE INDEX IF NOT EXISTS "idx_athlete_verifications_active_cnic_unique" ON "athlete_verifications" ("cnic_hash") WHERE "cnic_hash" IS NOT NULL AND "status" IN ('PENDING_REVIEW', 'PENDING', 'VERIFIED');
CREATE INDEX IF NOT EXISTS "idx_athlete_verifications_submitted_dob" ON "athlete_verifications" ("submitted_date_of_birth");
CREATE INDEX IF NOT EXISTS "idx_athlete_documents_athlete_id" ON "athlete_documents" ("athlete_id");
CREATE INDEX IF NOT EXISTS "idx_athlete_documents_active" ON "athlete_documents" ("athlete_id", "is_deleted");
CREATE INDEX IF NOT EXISTS "idx_athlete_biometric_history_athlete_created" ON "athlete_biometric_history" ("athlete_id", "created_at" DESC);
CREATE INDEX IF NOT EXISTS "idx_athlete_biometric_history_idem" ON "athlete_biometric_history" ("athlete_id", "idempotency_key");
CREATE INDEX IF NOT EXISTS "idx_manual_payment_submissions_event_id" ON "manual_payment_submissions" ("event_id");
CREATE INDEX IF NOT EXISTS "idx_manual_payment_submissions_registration_id" ON "manual_payment_submissions" ("registration_id");
CREATE INDEX IF NOT EXISTS "idx_manual_payment_submissions_status" ON "manual_payment_submissions" ("status");
CREATE UNIQUE INDEX IF NOT EXISTS "idx_manual_payment_submissions_active_ref_unique" ON "manual_payment_submissions" ("scope_key", "payment_method", "normalized_reference") WHERE "normalized_reference" IS NOT NULL AND "status" IN ('PENDING_VERIFICATION', 'VERIFIED');
CREATE UNIQUE INDEX IF NOT EXISTS "idx_manual_payment_submissions_active_reg_unique" ON "manual_payment_submissions" ("registration_id") WHERE "status" IN ('PENDING_VERIFICATION', 'CASH_DUE_AT_VENUE', 'VERIFIED');
CREATE INDEX IF NOT EXISTS "idx_radar_beacons_expires_at" ON "radar_beacons" ("expires_at");
CREATE INDEX IF NOT EXISTS "idx_radar_beacons_user_id" ON "radar_beacons" ("user_id");
CREATE INDEX IF NOT EXISTS "idx_athlete_profiles_province" ON "athlete_profiles" ("province");
CREATE INDEX IF NOT EXISTS "idx_athlete_profiles_weight_class" ON "athlete_profiles" ("weight_class");
CREATE INDEX IF NOT EXISTS "idx_athlete_profiles_right_elo" ON "athlete_profiles" ("right_arm_elo");
CREATE INDEX IF NOT EXISTS "idx_athlete_profiles_left_elo" ON "athlete_profiles" ("left_arm_elo");
CREATE INDEX IF NOT EXISTS "idx_athlete_profiles_searchable_deleted" ON "athlete_profiles" ("is_searchable", "is_deleted");
CREATE INDEX IF NOT EXISTS "idx_athlete_verifications_athlete_id" ON "athlete_verifications" ("athlete_id");
CREATE INDEX IF NOT EXISTS "idx_athlete_verifications_status" ON "athlete_verifications" ("status");
CREATE INDEX IF NOT EXISTS "idx_audit_events_action" ON "audit_events" ("action");
CREATE INDEX IF NOT EXISTS "idx_audit_events_actor_id" ON "audit_events" ("actor_id");
CREATE INDEX IF NOT EXISTS "idx_audit_events_created_at" ON "audit_events" ("created_at");
CREATE INDEX IF NOT EXISTS "idx_audit_logs_user_id" ON "audit_logs" ("user_id");
CREATE INDEX IF NOT EXISTS "idx_audit_logs_action" ON "audit_logs" ("action");
CREATE INDEX IF NOT EXISTS "idx_audit_logs_created_at" ON "audit_logs" ("created_at");
CREATE INDEX IF NOT EXISTS "idx_brackets_event_id" ON "brackets" ("event_id");
CREATE INDEX IF NOT EXISTS "idx_conversation_participants_user_id" ON "conversation_participants" ("user_id");
CREATE INDEX IF NOT EXISTS "idx_conversation_participants_conv_id" ON "conversation_participants" ("conversation_id");
CREATE UNIQUE INDEX IF NOT EXISTS "idx_conversation_participants_conv_user" ON "conversation_participants" ("conversation_id", "user_id");
CREATE INDEX IF NOT EXISTS "idx_event_registrations_event_id" ON "event_registrations" ("event_id");
CREATE INDEX IF NOT EXISTS "idx_event_registrations_athlete_id" ON "event_registrations" ("athlete_id");
CREATE INDEX IF NOT EXISTS "idx_events_organization_id" ON "events" ("organization_id");
CREATE INDEX IF NOT EXISTS "idx_events_organizer_id" ON "events" ("organizer_id");
CREATE INDEX IF NOT EXISTS "idx_events_status" ON "events" ("status");
CREATE INDEX IF NOT EXISTS "idx_events_start_date" ON "events" ("start_date");
CREATE INDEX IF NOT EXISTS "idx_matches_challenger_id" ON "matches" ("challenger_id");
CREATE INDEX IF NOT EXISTS "idx_matches_opponent_id" ON "matches" ("opponent_id");
CREATE INDEX IF NOT EXISTS "idx_matches_referee_id" ON "matches" ("referee_id");
CREATE INDEX IF NOT EXISTS "idx_matches_created_at" ON "matches" ("created_at");
CREATE INDEX IF NOT EXISTS "idx_messages_conv_created_at" ON "messages" ("conversation_id", "created_at");
CREATE INDEX IF NOT EXISTS "idx_messages_sender_id" ON "messages" ("sender_id");
CREATE INDEX IF NOT EXISTS "idx_notifications_user_id" ON "notifications" ("user_id");
CREATE INDEX IF NOT EXISTS "idx_notifications_user_status" ON "notifications" ("user_id", "status");
CREATE INDEX IF NOT EXISTS "idx_notifications_created_at" ON "notifications" ("created_at");
CREATE INDEX IF NOT EXISTS "idx_referee_certifications_user_id" ON "referee_certifications" ("user_id");
CREATE INDEX IF NOT EXISTS "idx_referee_certifications_status" ON "referee_certifications" ("status");
CREATE INDEX IF NOT EXISTS "idx_sanctions_user_status" ON "sanctions" ("user_id", "status");
CREATE INDEX IF NOT EXISTS "idx_tournament_matches_bracket_id" ON "tournament_matches" ("bracket_id");
CREATE INDEX IF NOT EXISTS "idx_tournament_matches_athlete_a_id" ON "tournament_matches" ("athlete_a_id");
CREATE INDEX IF NOT EXISTS "idx_tournament_matches_athlete_b_id" ON "tournament_matches" ("athlete_b_id");
CREATE INDEX IF NOT EXISTS "idx_tournament_matches_referee_id" ON "tournament_matches" ("referee_id");
CREATE INDEX IF NOT EXISTS "idx_tournament_matches_status" ON "tournament_matches" ("status");
CREATE INDEX IF NOT EXISTS "idx_user_sessions_user_id" ON "user_sessions" ("user_id");
CREATE INDEX IF NOT EXISTS "idx_user_sessions_user_revoked" ON "user_sessions" ("user_id", "is_revoked");
CREATE INDEX IF NOT EXISTS "idx_user_sessions_created_at" ON "user_sessions" ("created_at");

-- ===== S5: unique constraints (guarded) =====
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'athlete_profiles_user_id_unique' AND conrelid = 'public.athlete_profiles'::regclass) THEN
    ALTER TABLE "athlete_profiles" ADD CONSTRAINT "athlete_profiles_user_id_unique" UNIQUE ("user_id");
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'organizations_slug_unique' AND conrelid = 'public.organizations'::regclass) THEN
    ALTER TABLE "organizations" ADD CONSTRAINT "organizations_slug_unique" UNIQUE ("slug");
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'pending_actions_idempotency_key_unique' AND conrelid = 'public.pending_actions'::regclass) THEN
    ALTER TABLE "pending_actions" ADD CONSTRAINT "pending_actions_idempotency_key_unique" UNIQUE ("idempotency_key");
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'prestige_metrics_athlete_id_unique' AND conrelid = 'public.prestige_metrics'::regclass) THEN
    ALTER TABLE "prestige_metrics" ADD CONSTRAINT "prestige_metrics_athlete_id_unique" UNIQUE ("athlete_id");
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'user_communication_preferences_user_id_unique' AND conrelid = 'public.user_communication_preferences'::regclass) THEN
    ALTER TABLE "user_communication_preferences" ADD CONSTRAINT "user_communication_preferences_user_id_unique" UNIQUE ("user_id");
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'user_devices_device_id_unique' AND conrelid = 'public.user_devices'::regclass) THEN
    ALTER TABLE "user_devices" ADD CONSTRAINT "user_devices_device_id_unique" UNIQUE ("device_id");
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'users_email_unique' AND conrelid = 'public.users'::regclass) THEN
    ALTER TABLE "users" ADD CONSTRAINT "users_email_unique" UNIQUE ("email");
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'users_username_unique' AND conrelid = 'public.users'::regclass) THEN
    ALTER TABLE "users" ADD CONSTRAINT "users_username_unique" UNIQUE ("username");
  END IF;
END $$;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'tickets_confirmation_code_unique' AND conrelid = 'public.tickets'::regclass) THEN
    ALTER TABLE "tickets" ADD CONSTRAINT "tickets_confirmation_code_unique" UNIQUE ("confirmation_code");
  END IF;
END $$;

-- ===== S6: idempotent data backfills and identity triggers (verbatim from chain) =====
INSERT INTO "user_role_grants" ("user_id", "role", "status") SELECT "id", "role", 'ACTIVE' FROM "users" ON CONFLICT ("user_id", "role") DO NOTHING;
DO $$ DECLARE u RECORD; codes jsonb; new_codes jsonb; c text; hashed text; BEGIN FOR u IN SELECT id, mfa_recovery_codes FROM users WHERE mfa_recovery_codes IS NOT NULL AND mfa_recovery_codes != '' LOOP BEGIN codes := u.mfa_recovery_codes::jsonb; IF jsonb_typeof(codes) = 'array' THEN new_codes := '[]'::jsonb; FOR c IN SELECT jsonb_array_elements_text(codes) LOOP IF length(c) = 64 AND c ~ '^[0-9a-fA-F]{64}$' THEN new_codes := new_codes || jsonb_build_array(lower(c)); ELSE hashed := encode(sha256(upper(trim(c))::bytea), 'hex'); new_codes := new_codes || jsonb_build_array(hashed); END IF; END LOOP; UPDATE users SET mfa_recovery_codes = new_codes::text WHERE id = u.id; END IF; EXCEPTION WHEN OTHERS THEN NULL; END; END LOOP; END $$;
ALTER TABLE users ADD COLUMN IF NOT EXISTS profile_qr_code VARCHAR(255);
UPDATE users SET profile_qr_code = 'ARMSPHERE-ATHLETE-QR:' || id::text WHERE profile_qr_code IS NULL OR btrim(profile_qr_code) = '';
ALTER TABLE users ALTER COLUMN profile_qr_code SET DEFAULT ('ARMSPHERE-ATHLETE-QR:' || gen_random_uuid()::text), ALTER COLUMN profile_qr_code SET NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS idx_users_profile_qr_code ON users(profile_qr_code);
CREATE OR REPLACE FUNCTION armsphere_assign_canonical_profile_qr() RETURNS TRIGGER AS $$ BEGIN IF NEW.id IS NULL THEN NEW.id := gen_random_uuid(); END IF; IF NEW.profile_qr_code IS NULL OR btrim(NEW.profile_qr_code) = '' THEN NEW.profile_qr_code := 'ARMSPHERE-ATHLETE-QR:' || NEW.id::text; END IF; RETURN NEW; END; $$ LANGUAGE plpgsql;
DROP TRIGGER IF EXISTS trg_users_assign_profile_qr ON users;
CREATE TRIGGER trg_users_assign_profile_qr BEFORE INSERT ON users FOR EACH ROW EXECUTE FUNCTION armsphere_assign_canonical_profile_qr();
CREATE OR REPLACE FUNCTION armsphere_protect_immutable_profile_qr() RETURNS TRIGGER AS $$ BEGIN IF OLD.profile_qr_code IS NOT NULL AND NEW.profile_qr_code IS DISTINCT FROM OLD.profile_qr_code THEN NEW.profile_qr_code := OLD.profile_qr_code; END IF; RETURN NEW; END; $$ LANGUAGE plpgsql;
DROP TRIGGER IF EXISTS trg_users_protect_profile_qr ON users;
CREATE TRIGGER trg_users_protect_profile_qr BEFORE UPDATE ON users FOR EACH ROW EXECUTE FUNCTION armsphere_protect_immutable_profile_qr();
ALTER TABLE athlete_profiles ADD COLUMN IF NOT EXISTS profile_qr_code VARCHAR(255);
UPDATE athlete_profiles ap SET profile_qr_code = u.profile_qr_code FROM users u WHERE ap.user_id = u.id AND (ap.profile_qr_code IS NULL OR ap.profile_qr_code IS DISTINCT FROM u.profile_qr_code);
CREATE INDEX IF NOT EXISTS idx_athlete_profiles_profile_qr_code ON athlete_profiles(profile_qr_code);
ALTER TABLE event_registrations ADD COLUMN IF NOT EXISTS profile_qr_code VARCHAR(255), ADD COLUMN IF NOT EXISTS athlete_full_name VARCHAR(255), ADD COLUMN IF NOT EXISTS checked_in_at TIMESTAMP, ADD COLUMN IF NOT EXISTS checked_in_by UUID REFERENCES users(id);
UPDATE event_registrations er SET profile_qr_code = COALESCE(NULLIF(btrim(er.profile_qr_code), ''), u.profile_qr_code), athlete_full_name = COALESCE(NULLIF(btrim(er.athlete_full_name), ''), ap.display_name, u.full_name) FROM athlete_profiles ap JOIN users u ON u.id = ap.user_id WHERE er.athlete_id = ap.id AND ( er.profile_qr_code IS NULL OR btrim(er.profile_qr_code) = '' OR er.athlete_full_name IS NULL OR btrim(er.athlete_full_name) = '' );
CREATE INDEX IF NOT EXISTS idx_event_registrations_profile_qr_code ON event_registrations(profile_qr_code);
UPDATE organizations SET name = REPLACE( REPLACE( REPLACE(name, 'ARMWRESLING', 'ARMWRESTLING'), 'Armwresling', 'Armwrestling' ), 'armwresling', 'armwrestling' ) WHERE name ILIKE '%ARMWRESLING%';
UPDATE "matches" SET "pair_fingerprint" = LEAST("challenger_id"::text, "opponent_id"::text) || ':' || GREATEST("challenger_id"::text, "opponent_id"::text) || ':' || UPPER("arm") WHERE "pair_fingerprint" IS NULL;

COMMIT;

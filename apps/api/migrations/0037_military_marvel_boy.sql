CREATE TABLE "athlete_biometric_history" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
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
	"created_at" timestamp DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "manual_payment_submissions" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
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
	"updated_at" timestamp DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "official_certificates" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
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
	CONSTRAINT "official_certificates_idempotency_key_unique" UNIQUE("idempotency_key")
);
--> statement-breakpoint
CREATE TABLE "organizations" (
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
	"pkr_payment_config" jsonb,
	"created_at" timestamp DEFAULT now() NOT NULL,
	"updated_at" timestamp DEFAULT now() NOT NULL,
	CONSTRAINT "organizations_slug_unique" UNIQUE("slug")
);
--> statement-breakpoint
CREATE TABLE "phone_otp_challenges" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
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
	"created_at" timestamp DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "radar_beacons" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"user_id" uuid NOT NULL,
	"beacon_type" varchar(30) NOT NULL,
	"title" varchar(255) NOT NULL,
	"latitude" real NOT NULL,
	"longitude" real NOT NULL,
	"weight_class" varchar(50),
	"arm_preference" varchar(20),
	"expires_at" timestamp NOT NULL,
	"created_at" timestamp DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "role_applications" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"user_id" uuid NOT NULL,
	"athlete_id" uuid,
	"target_organization_id" uuid,
	"role" varchar(50) NOT NULL,
	"status" varchar(50) DEFAULT 'PENDING' NOT NULL,
	"experience_details" text,
	"certification_number" varchar(100),
	"documents" jsonb,
	"reviewer_id" uuid,
	"reviewed_at" timestamp,
	"review_notes" text,
	"created_at" timestamp DEFAULT now() NOT NULL,
	"updated_at" timestamp DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "sparring_invites" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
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
	"responded_at" timestamp
);
--> statement-breakpoint
CREATE TABLE "support_ticket_messages" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"ticket_id" uuid NOT NULL,
	"sender_id" uuid NOT NULL,
	"message" text NOT NULL,
	"is_internal" boolean DEFAULT false NOT NULL,
	"created_at" timestamp DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "support_tickets" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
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
	"updated_at" timestamp DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "team_challenge_bouts" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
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
	"created_at" timestamp DEFAULT now() NOT NULL,
	"updated_at" timestamp DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "team_challenges" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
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
	"created_at" timestamp DEFAULT now() NOT NULL,
	"updated_at" timestamp DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "tournament_table_queue" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"table_id" uuid NOT NULL,
	"match_id" uuid NOT NULL,
	"position" integer NOT NULL,
	"created_at" timestamp DEFAULT now() NOT NULL,
	"updated_at" timestamp DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "user_device_bindings" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"user_id" uuid NOT NULL,
	"install_id" varchar(128) NOT NULL,
	"platform" varchar(32) DEFAULT 'unknown' NOT NULL,
	"attestation_signal" varchar(128),
	"risk_score" integer DEFAULT 0 NOT NULL,
	"last_seen_at" timestamp DEFAULT now() NOT NULL,
	"revoked_at" timestamp,
	"created_at" timestamp DEFAULT now() NOT NULL
);
--> statement-breakpoint
CREATE TABLE "user_role_grants" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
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
	"updated_at" timestamp DEFAULT now() NOT NULL
);
--> statement-breakpoint
ALTER TABLE "disputes" DROP CONSTRAINT "disputes_match_id_tournament_matches_id_fk";
--> statement-breakpoint
ALTER TABLE "athlete_biometrics" ADD COLUMN "canonical_unit" varchar(10) DEFAULT 'cm' NOT NULL;--> statement-breakpoint
ALTER TABLE "athlete_biometrics" ADD COLUMN "verification_status" varchar(40) DEFAULT 'SELF_REPORTED' NOT NULL;--> statement-breakpoint
ALTER TABLE "athlete_biometrics" ADD COLUMN "measurement_source" varchar(40) DEFAULT 'SELF_REPORTED' NOT NULL;--> statement-breakpoint
ALTER TABLE "athlete_biometrics" ADD COLUMN "verified_by" uuid;--> statement-breakpoint
ALTER TABLE "athlete_biometrics" ADD COLUMN "verified_at" timestamp;--> statement-breakpoint
ALTER TABLE "athlete_biometrics" ADD COLUMN "verified_event_id" uuid;--> statement-breakpoint
ALTER TABLE "athlete_biometrics" ADD COLUMN "version" integer DEFAULT 1 NOT NULL;--> statement-breakpoint
ALTER TABLE "athlete_biometrics" ADD COLUMN "last_idempotency_key" varchar(255);--> statement-breakpoint
ALTER TABLE "athlete_clubs" ADD COLUMN "latitude" real;--> statement-breakpoint
ALTER TABLE "athlete_clubs" ADD COLUMN "longitude" real;--> statement-breakpoint
ALTER TABLE "athlete_documents" ADD COLUMN "mime_type" varchar(100);--> statement-breakpoint
ALTER TABLE "athlete_documents" ADD COLUMN "size_bytes" integer;--> statement-breakpoint
ALTER TABLE "athlete_documents" ADD COLUMN "retention_policy" varchar(64) DEFAULT 'PURGE_ON_FINAL_DECISION' NOT NULL;--> statement-breakpoint
ALTER TABLE "athlete_documents" ADD COLUMN "deleted_at" timestamp;--> statement-breakpoint
ALTER TABLE "athlete_documents" ADD COLUMN "deleted_reason" varchar(120);--> statement-breakpoint
ALTER TABLE "athlete_documents" ADD COLUMN "storage_purged_at" timestamp;--> statement-breakpoint
ALTER TABLE "athlete_profiles" ADD COLUMN "latitude" real;--> statement-breakpoint
ALTER TABLE "athlete_profiles" ADD COLUMN "longitude" real;--> statement-breakpoint
ALTER TABLE "athlete_profiles" ADD COLUMN "location_visibility" varchar(20) DEFAULT 'AREA' NOT NULL;--> statement-breakpoint
ALTER TABLE "athlete_profiles" ADD COLUMN "location_fuzz_seed" varchar(64);--> statement-breakpoint
ALTER TABLE "athlete_profiles" ADD COLUMN "profile_qr_code" varchar(255);--> statement-breakpoint
ALTER TABLE "athlete_verifications" ADD COLUMN "cnic_hash" varchar(64);--> statement-breakpoint
ALTER TABLE "athlete_verifications" ADD COLUMN "cnic_last4" varchar(4);--> statement-breakpoint
ALTER TABLE "athlete_verifications" ADD COLUMN "submitted_full_name" varchar(255);--> statement-breakpoint
ALTER TABLE "athlete_verifications" ADD COLUMN "submitted_date_of_birth" timestamp;--> statement-breakpoint
ALTER TABLE "athlete_verifications" ADD COLUMN "profile_name_snapshot" varchar(255);--> statement-breakpoint
ALTER TABLE "athlete_verifications" ADD COLUMN "name_discrepancy_flag" boolean DEFAULT false NOT NULL;--> statement-breakpoint
ALTER TABLE "athlete_verifications" ADD COLUMN "duplicate_candidate_ids" jsonb;--> statement-breakpoint
ALTER TABLE "athlete_verifications" ADD COLUMN "cnic_document_id" uuid;--> statement-breakpoint
ALTER TABLE "athlete_verifications" ADD COLUMN "selfie_document_id" uuid;--> statement-breakpoint
ALTER TABLE "athlete_verifications" ADD COLUMN "ocr_extracted_payload" jsonb;--> statement-breakpoint
ALTER TABLE "athlete_verifications" ADD COLUMN "submitted_at" timestamp;--> statement-breakpoint
ALTER TABLE "athlete_verifications" ADD COLUMN "reviewed_at" timestamp;--> statement-breakpoint
ALTER TABLE "athlete_verifications" ADD COLUMN "resubmission_requested_fields" jsonb;--> statement-breakpoint
ALTER TABLE "athlete_verifications" ADD COLUMN "images_purged_at" timestamp;--> statement-breakpoint
ALTER TABLE "athlete_verifications" ADD COLUMN "images_purge_reason" varchar(120);--> statement-breakpoint
ALTER TABLE "athlete_verifications" ADD COLUMN "privacy_consent_at" timestamp;--> statement-breakpoint
ALTER TABLE "athlete_verifications" ADD COLUMN "privacy_policy_version" varchar(32);--> statement-breakpoint
ALTER TABLE "athlete_verifications" ADD COLUMN "review_version" integer DEFAULT 0 NOT NULL;--> statement-breakpoint
ALTER TABLE "disputes" ADD COLUMN "province" varchar(100);--> statement-breakpoint
ALTER TABLE "event_registrations" ADD COLUMN "payment_status" varchar(40);--> statement-breakpoint
ALTER TABLE "event_registrations" ADD COLUMN "payment_amount_pkr" integer;--> statement-breakpoint
ALTER TABLE "event_registrations" ADD COLUMN "guest_count" integer DEFAULT 0 NOT NULL;--> statement-breakpoint
ALTER TABLE "event_registrations" ADD COLUMN "profile_qr_code" varchar(255);--> statement-breakpoint
ALTER TABLE "event_registrations" ADD COLUMN "athlete_full_name" varchar(255);--> statement-breakpoint
ALTER TABLE "event_registrations" ADD COLUMN "checked_in_at" timestamp;--> statement-breakpoint
ALTER TABLE "event_registrations" ADD COLUMN "checked_in_by" uuid;--> statement-breakpoint
ALTER TABLE "events" ADD COLUMN "entry_fee_pkr" integer;--> statement-breakpoint
ALTER TABLE "events" ADD COLUMN "organization_id" uuid;--> statement-breakpoint
ALTER TABLE "events" ADD COLUMN "pkr_payment_config" jsonb;--> statement-breakpoint
ALTER TABLE "events" ADD COLUMN "step1_config" jsonb;--> statement-breakpoint
ALTER TABLE "events" ADD COLUMN "schedule_milestones" jsonb;--> statement-breakpoint
ALTER TABLE "events" ADD COLUMN "latitude" real;--> statement-breakpoint
ALTER TABLE "events" ADD COLUMN "longitude" real;--> statement-breakpoint
ALTER TABLE "informal_events" ADD COLUMN "latitude" real;--> statement-breakpoint
ALTER TABLE "informal_events" ADD COLUMN "longitude" real;--> statement-breakpoint
ALTER TABLE "match_tables" ADD COLUMN "event_id" uuid NOT NULL;--> statement-breakpoint
ALTER TABLE "matches" ADD COLUMN "province" varchar(100);--> statement-breakpoint
ALTER TABLE "matches" ADD COLUMN "match_context" varchar(32) DEFAULT 'STANDALONE' NOT NULL;--> statement-breakpoint
ALTER TABLE "matches" ADD COLUMN "tournament_id" uuid;--> statement-breakpoint
ALTER TABLE "matches" ADD COLUMN "division_key" varchar(120);--> statement-breakpoint
ALTER TABLE "matches" ADD COLUMN "round_number" integer;--> statement-breakpoint
ALTER TABLE "matches" ADD COLUMN "tournament_bout_id" varchar(120);--> statement-breakpoint
ALTER TABLE "matches" ADD COLUMN "team_challenge_bout_id" varchar(120);--> statement-breakpoint
ALTER TABLE "matches" ADD COLUMN "pair_fingerprint" varchar(160);--> statement-breakpoint
ALTER TABLE "matches" ADD COLUMN "athlete_a_elo_before" integer;--> statement-breakpoint
ALTER TABLE "matches" ADD COLUMN "athlete_a_elo_after" integer;--> statement-breakpoint
ALTER TABLE "matches" ADD COLUMN "athlete_a_elo_delta" integer;--> statement-breakpoint
ALTER TABLE "matches" ADD COLUMN "athlete_b_elo_before" integer;--> statement-breakpoint
ALTER TABLE "matches" ADD COLUMN "athlete_b_elo_after" integer;--> statement-breakpoint
ALTER TABLE "matches" ADD COLUMN "athlete_b_elo_delta" integer;--> statement-breakpoint
ALTER TABLE "matches" ADD COLUMN "overrides_match_id" uuid;--> statement-breakpoint
ALTER TABLE "matches" ADD COLUMN "superseded_by_match_id" uuid;--> statement-breakpoint
ALTER TABLE "matches" ADD COLUMN "override_reason" text;--> statement-breakpoint
ALTER TABLE "matches" ADD COLUMN "overridden_at" timestamp;--> statement-breakpoint
ALTER TABLE "matches" ADD COLUMN "overridden_by_user_id" uuid;--> statement-breakpoint
ALTER TABLE "official_weighins" ADD COLUMN "unit" varchar(10) DEFAULT 'kg' NOT NULL;--> statement-breakpoint
ALTER TABLE "referee_certifications" ADD COLUMN "athlete_id" uuid;--> statement-breakpoint
ALTER TABLE "referee_certifications" ADD COLUMN "issuing_organization_id" uuid;--> statement-breakpoint
ALTER TABLE "referee_certifications" ADD COLUMN "issued_by_user_id" uuid;--> statement-breakpoint
ALTER TABLE "referee_certifications" ADD COLUMN "notes" text;--> statement-breakpoint
ALTER TABLE "sanctions" ADD COLUMN "province" varchar(100);--> statement-breakpoint
ALTER TABLE "teams" ADD COLUMN "city" varchar(120);--> statement-breakpoint
ALTER TABLE "teams" ADD COLUMN "region" varchar(120);--> statement-breakpoint
ALTER TABLE "teams" ADD COLUMN "wins" integer DEFAULT 0 NOT NULL;--> statement-breakpoint
ALTER TABLE "teams" ADD COLUMN "losses" integer DEFAULT 0 NOT NULL;--> statement-breakpoint
ALTER TABLE "teams" ADD COLUMN "draws" integer DEFAULT 0 NOT NULL;--> statement-breakpoint
ALTER TABLE "teams" ADD COLUMN "club_war_wins" integer DEFAULT 0 NOT NULL;--> statement-breakpoint
ALTER TABLE "teams" ADD COLUMN "club_war_losses" integer DEFAULT 0 NOT NULL;--> statement-breakpoint
ALTER TABLE "teams" ADD COLUMN "club_war_draws" integer DEFAULT 0 NOT NULL;--> statement-breakpoint
ALTER TABLE "tournament_matches" ADD COLUMN "province" varchar(100);--> statement-breakpoint
ALTER TABLE "users" ADD COLUMN "profile_qr_code" varchar(255) DEFAULT 'ARMSPHERE-ATHLETE-QR:' || gen_random_uuid()::text NOT NULL;--> statement-breakpoint
ALTER TABLE "users" ADD COLUMN "province" varchar(100);--> statement-breakpoint
ALTER TABLE "users" ADD COLUMN "phone_number_e164" varchar(20);--> statement-breakpoint
ALTER TABLE "users" ADD COLUMN "phone_number_hash" varchar(64);--> statement-breakpoint
ALTER TABLE "users" ADD COLUMN "phone_verification_status" varchar(30) DEFAULT 'UNVERIFIED' NOT NULL;--> statement-breakpoint
ALTER TABLE "users" ADD COLUMN "phone_verified_at" timestamp;--> statement-breakpoint
ALTER TABLE "venue_partners" ADD COLUMN "latitude" real;--> statement-breakpoint
ALTER TABLE "venue_partners" ADD COLUMN "longitude" real;--> statement-breakpoint
ALTER TABLE "athlete_biometric_history" ADD CONSTRAINT "athlete_biometric_history_athlete_id_users_id_fk" FOREIGN KEY ("athlete_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "athlete_biometric_history" ADD CONSTRAINT "athlete_biometric_history_updated_by_users_id_fk" FOREIGN KEY ("updated_by") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "athlete_biometric_history" ADD CONSTRAINT "athlete_biometric_history_verified_by_official_id_users_id_fk" FOREIGN KEY ("verified_by_official_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "manual_payment_submissions" ADD CONSTRAINT "manual_payment_submissions_event_id_events_id_fk" FOREIGN KEY ("event_id") REFERENCES "public"."events"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "manual_payment_submissions" ADD CONSTRAINT "manual_payment_submissions_organization_id_organizations_id_fk" FOREIGN KEY ("organization_id") REFERENCES "public"."organizations"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "manual_payment_submissions" ADD CONSTRAINT "manual_payment_submissions_registration_id_event_registrations_id_fk" FOREIGN KEY ("registration_id") REFERENCES "public"."event_registrations"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "manual_payment_submissions" ADD CONSTRAINT "manual_payment_submissions_athlete_id_athlete_profiles_id_fk" FOREIGN KEY ("athlete_id") REFERENCES "public"."athlete_profiles"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "manual_payment_submissions" ADD CONSTRAINT "manual_payment_submissions_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "manual_payment_submissions" ADD CONSTRAINT "manual_payment_submissions_reviewed_by_user_id_users_id_fk" FOREIGN KEY ("reviewed_by_user_id") REFERENCES "public"."users"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "manual_payment_submissions" ADD CONSTRAINT "manual_payment_submissions_cash_collected_by_user_id_users_id_fk" FOREIGN KEY ("cash_collected_by_user_id") REFERENCES "public"."users"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "official_certificates" ADD CONSTRAINT "official_certificates_event_id_events_id_fk" FOREIGN KEY ("event_id") REFERENCES "public"."events"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "official_certificates" ADD CONSTRAINT "official_certificates_recipient_user_id_users_id_fk" FOREIGN KEY ("recipient_user_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "official_certificates" ADD CONSTRAINT "official_certificates_issuer_user_id_users_id_fk" FOREIGN KEY ("issuer_user_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "phone_otp_challenges" ADD CONSTRAINT "phone_otp_challenges_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "radar_beacons" ADD CONSTRAINT "radar_beacons_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "role_applications" ADD CONSTRAINT "role_applications_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "role_applications" ADD CONSTRAINT "role_applications_target_organization_id_organizations_id_fk" FOREIGN KEY ("target_organization_id") REFERENCES "public"."organizations"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "role_applications" ADD CONSTRAINT "role_applications_reviewer_id_users_id_fk" FOREIGN KEY ("reviewer_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "sparring_invites" ADD CONSTRAINT "sparring_invites_sender_team_id_teams_id_fk" FOREIGN KEY ("sender_team_id") REFERENCES "public"."teams"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "sparring_invites" ADD CONSTRAINT "sparring_invites_recipient_team_id_teams_id_fk" FOREIGN KEY ("recipient_team_id") REFERENCES "public"."teams"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "sparring_invites" ADD CONSTRAINT "sparring_invites_creator_id_users_id_fk" FOREIGN KEY ("creator_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "sparring_invites" ADD CONSTRAINT "sparring_invites_responder_id_users_id_fk" FOREIGN KEY ("responder_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "support_ticket_messages" ADD CONSTRAINT "support_ticket_messages_ticket_id_support_tickets_id_fk" FOREIGN KEY ("ticket_id") REFERENCES "public"."support_tickets"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "support_ticket_messages" ADD CONSTRAINT "support_ticket_messages_sender_id_users_id_fk" FOREIGN KEY ("sender_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "support_tickets" ADD CONSTRAINT "support_tickets_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "support_tickets" ADD CONSTRAINT "support_tickets_assigned_agent_id_users_id_fk" FOREIGN KEY ("assigned_agent_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "support_tickets" ADD CONSTRAINT "support_tickets_resolved_by_id_users_id_fk" FOREIGN KEY ("resolved_by_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "team_challenge_bouts" ADD CONSTRAINT "team_challenge_bouts_challenge_id_team_challenges_id_fk" FOREIGN KEY ("challenge_id") REFERENCES "public"."team_challenges"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "team_challenge_bouts" ADD CONSTRAINT "team_challenge_bouts_challenger_athlete_id_athlete_profiles_id_fk" FOREIGN KEY ("challenger_athlete_id") REFERENCES "public"."athlete_profiles"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "team_challenge_bouts" ADD CONSTRAINT "team_challenge_bouts_opponent_athlete_id_athlete_profiles_id_fk" FOREIGN KEY ("opponent_athlete_id") REFERENCES "public"."athlete_profiles"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "team_challenge_bouts" ADD CONSTRAINT "team_challenge_bouts_winner_athlete_id_athlete_profiles_id_fk" FOREIGN KEY ("winner_athlete_id") REFERENCES "public"."athlete_profiles"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "team_challenge_bouts" ADD CONSTRAINT "team_challenge_bouts_match_id_matches_id_fk" FOREIGN KEY ("match_id") REFERENCES "public"."matches"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "team_challenges" ADD CONSTRAINT "team_challenges_challenger_team_id_teams_id_fk" FOREIGN KEY ("challenger_team_id") REFERENCES "public"."teams"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "team_challenges" ADD CONSTRAINT "team_challenges_opponent_team_id_teams_id_fk" FOREIGN KEY ("opponent_team_id") REFERENCES "public"."teams"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "team_challenges" ADD CONSTRAINT "team_challenges_created_by_user_id_users_id_fk" FOREIGN KEY ("created_by_user_id") REFERENCES "public"."users"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "team_challenges" ADD CONSTRAINT "team_challenges_referee_user_id_users_id_fk" FOREIGN KEY ("referee_user_id") REFERENCES "public"."users"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "team_challenges" ADD CONSTRAINT "team_challenges_schedule_proposed_by_team_id_teams_id_fk" FOREIGN KEY ("schedule_proposed_by_team_id") REFERENCES "public"."teams"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "team_challenges" ADD CONSTRAINT "team_challenges_counter_proposed_by_team_id_teams_id_fk" FOREIGN KEY ("counter_proposed_by_team_id") REFERENCES "public"."teams"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "team_challenges" ADD CONSTRAINT "team_challenges_scorecard_submitted_by_team_id_teams_id_fk" FOREIGN KEY ("scorecard_submitted_by_team_id") REFERENCES "public"."teams"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "team_challenges" ADD CONSTRAINT "team_challenges_winner_team_id_teams_id_fk" FOREIGN KEY ("winner_team_id") REFERENCES "public"."teams"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "tournament_table_queue" ADD CONSTRAINT "tournament_table_queue_table_id_match_tables_id_fk" FOREIGN KEY ("table_id") REFERENCES "public"."match_tables"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "tournament_table_queue" ADD CONSTRAINT "tournament_table_queue_match_id_tournament_matches_id_fk" FOREIGN KEY ("match_id") REFERENCES "public"."tournament_matches"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "user_device_bindings" ADD CONSTRAINT "user_device_bindings_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "user_role_grants" ADD CONSTRAINT "user_role_grants_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "user_role_grants" ADD CONSTRAINT "user_role_grants_granted_by_users_id_fk" FOREIGN KEY ("granted_by") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
CREATE INDEX "idx_athlete_biometric_history_athlete_created" ON "athlete_biometric_history" USING btree ("athlete_id","created_at");--> statement-breakpoint
CREATE INDEX "idx_athlete_biometric_history_idem" ON "athlete_biometric_history" USING btree ("athlete_id","idempotency_key");--> statement-breakpoint
CREATE INDEX "idx_manual_payment_submissions_event_id" ON "manual_payment_submissions" USING btree ("event_id");--> statement-breakpoint
CREATE INDEX "idx_manual_payment_submissions_registration_id" ON "manual_payment_submissions" USING btree ("registration_id");--> statement-breakpoint
CREATE INDEX "idx_manual_payment_submissions_status" ON "manual_payment_submissions" USING btree ("status");--> statement-breakpoint
CREATE UNIQUE INDEX "idx_manual_payment_submissions_active_ref_unique" ON "manual_payment_submissions" USING btree ("scope_key","payment_method","normalized_reference") WHERE "manual_payment_submissions"."normalized_reference" IS NOT NULL AND "manual_payment_submissions"."status" IN ('PENDING_VERIFICATION', 'VERIFIED');--> statement-breakpoint
CREATE UNIQUE INDEX "idx_manual_payment_submissions_active_reg_unique" ON "manual_payment_submissions" USING btree ("registration_id") WHERE "manual_payment_submissions"."status" IN ('PENDING_VERIFICATION', 'CASH_DUE_AT_VENUE', 'VERIFIED');--> statement-breakpoint
CREATE INDEX "idx_phone_otp_challenges_phone_hash" ON "phone_otp_challenges" USING btree ("phone_hash");--> statement-breakpoint
CREATE INDEX "idx_phone_otp_challenges_user_id" ON "phone_otp_challenges" USING btree ("user_id");--> statement-breakpoint
CREATE INDEX "idx_phone_otp_challenges_expires_at" ON "phone_otp_challenges" USING btree ("expires_at");--> statement-breakpoint
CREATE INDEX "idx_radar_beacons_expires_at" ON "radar_beacons" USING btree ("expires_at");--> statement-breakpoint
CREATE INDEX "idx_radar_beacons_user_id" ON "radar_beacons" USING btree ("user_id");--> statement-breakpoint
CREATE INDEX "idx_role_applications_user_role_status" ON "role_applications" USING btree ("user_id","role","status");--> statement-breakpoint
CREATE INDEX "idx_role_applications_status" ON "role_applications" USING btree ("status");--> statement-breakpoint
CREATE INDEX "idx_role_applications_target_org_status" ON "role_applications" USING btree ("target_organization_id","status");--> statement-breakpoint
CREATE INDEX "idx_sparring_invites_sender_team" ON "sparring_invites" USING btree ("sender_team_id");--> statement-breakpoint
CREATE INDEX "idx_sparring_invites_recipient_team" ON "sparring_invites" USING btree ("recipient_team_id");--> statement-breakpoint
CREATE INDEX "idx_sparring_invites_status" ON "sparring_invites" USING btree ("status");--> statement-breakpoint
CREATE INDEX "idx_support_ticket_messages_ticket" ON "support_ticket_messages" USING btree ("ticket_id");--> statement-breakpoint
CREATE INDEX "idx_support_ticket_messages_sender" ON "support_ticket_messages" USING btree ("sender_id");--> statement-breakpoint
CREATE INDEX "idx_support_tickets_user" ON "support_tickets" USING btree ("user_id");--> statement-breakpoint
CREATE INDEX "idx_support_tickets_agent" ON "support_tickets" USING btree ("assigned_agent_id");--> statement-breakpoint
CREATE INDEX "idx_support_tickets_status" ON "support_tickets" USING btree ("status");--> statement-breakpoint
CREATE INDEX "idx_support_tickets_created_at" ON "support_tickets" USING btree ("created_at");--> statement-breakpoint
CREATE INDEX "idx_team_challenge_bouts_challenge" ON "team_challenge_bouts" USING btree ("challenge_id","bout_order");--> statement-breakpoint
CREATE INDEX "idx_team_challenges_challenger_team" ON "team_challenges" USING btree ("challenger_team_id","status");--> statement-breakpoint
CREATE INDEX "idx_team_challenges_opponent_team" ON "team_challenges" USING btree ("opponent_team_id","status");--> statement-breakpoint
CREATE INDEX "idx_team_challenges_referee" ON "team_challenges" USING btree ("referee_user_id","referee_status");--> statement-breakpoint
CREATE UNIQUE INDEX "idx_tournament_table_queue_match_id" ON "tournament_table_queue" USING btree ("match_id");--> statement-breakpoint
CREATE UNIQUE INDEX "idx_tournament_table_queue_table_position" ON "tournament_table_queue" USING btree ("table_id","position");--> statement-breakpoint
CREATE INDEX "idx_tournament_table_queue_table_id" ON "tournament_table_queue" USING btree ("table_id");--> statement-breakpoint
CREATE UNIQUE INDEX "idx_user_device_bindings_user_install" ON "user_device_bindings" USING btree ("user_id","install_id");--> statement-breakpoint
CREATE INDEX "idx_user_device_bindings_install_id" ON "user_device_bindings" USING btree ("install_id");--> statement-breakpoint
CREATE UNIQUE INDEX "idx_user_role_grants_user_role" ON "user_role_grants" USING btree ("user_id","role");--> statement-breakpoint
CREATE INDEX "idx_user_role_grants_user_status" ON "user_role_grants" USING btree ("user_id","status");--> statement-breakpoint
ALTER TABLE "athlete_biometrics" ADD CONSTRAINT "athlete_biometrics_verified_by_users_id_fk" FOREIGN KEY ("verified_by") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "event_registrations" ADD CONSTRAINT "event_registrations_checked_in_by_users_id_fk" FOREIGN KEY ("checked_in_by") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "events" ADD CONSTRAINT "events_organization_id_organizations_id_fk" FOREIGN KEY ("organization_id") REFERENCES "public"."organizations"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "match_tables" ADD CONSTRAINT "match_tables_event_id_events_id_fk" FOREIGN KEY ("event_id") REFERENCES "public"."events"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "matches" ADD CONSTRAINT "matches_tournament_id_events_id_fk" FOREIGN KEY ("tournament_id") REFERENCES "public"."events"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "matches" ADD CONSTRAINT "matches_overridden_by_user_id_users_id_fk" FOREIGN KEY ("overridden_by_user_id") REFERENCES "public"."users"("id") ON DELETE no action ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "referee_certifications" ADD CONSTRAINT "referee_certifications_issuing_organization_id_organizations_id_fk" FOREIGN KEY ("issuing_organization_id") REFERENCES "public"."organizations"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
ALTER TABLE "referee_certifications" ADD CONSTRAINT "referee_certifications_issued_by_user_id_users_id_fk" FOREIGN KEY ("issued_by_user_id") REFERENCES "public"."users"("id") ON DELETE set null ON UPDATE no action;--> statement-breakpoint
CREATE INDEX "idx_athlete_documents_athlete_id" ON "athlete_documents" USING btree ("athlete_id");--> statement-breakpoint
CREATE INDEX "idx_athlete_documents_active" ON "athlete_documents" USING btree ("athlete_id","is_deleted");--> statement-breakpoint
CREATE INDEX "idx_athlete_profiles_province" ON "athlete_profiles" USING btree ("province");--> statement-breakpoint
CREATE INDEX "idx_athlete_profiles_weight_class" ON "athlete_profiles" USING btree ("weight_class");--> statement-breakpoint
CREATE INDEX "idx_athlete_profiles_right_elo" ON "athlete_profiles" USING btree ("right_arm_elo");--> statement-breakpoint
CREATE INDEX "idx_athlete_profiles_left_elo" ON "athlete_profiles" USING btree ("left_arm_elo");--> statement-breakpoint
CREATE INDEX "idx_athlete_profiles_searchable_deleted" ON "athlete_profiles" USING btree ("is_searchable","is_deleted");--> statement-breakpoint
CREATE INDEX "idx_athlete_profiles_profile_qr_code" ON "athlete_profiles" USING btree ("profile_qr_code");--> statement-breakpoint
CREATE INDEX "idx_athlete_verifications_athlete_id" ON "athlete_verifications" USING btree ("athlete_id");--> statement-breakpoint
CREATE INDEX "idx_athlete_verifications_status" ON "athlete_verifications" USING btree ("status");--> statement-breakpoint
CREATE UNIQUE INDEX "idx_athlete_verifications_active_cnic_unique" ON "athlete_verifications" USING btree ("cnic_hash") WHERE "athlete_verifications"."cnic_hash" IS NOT NULL AND "athlete_verifications"."status" IN ('PENDING_REVIEW', 'PENDING', 'VERIFIED');--> statement-breakpoint
CREATE INDEX "idx_athlete_verifications_submitted_dob" ON "athlete_verifications" USING btree ("submitted_date_of_birth");--> statement-breakpoint
CREATE INDEX "idx_audit_events_action" ON "audit_events" USING btree ("action");--> statement-breakpoint
CREATE INDEX "idx_audit_events_actor_id" ON "audit_events" USING btree ("actor_id");--> statement-breakpoint
CREATE INDEX "idx_audit_events_created_at" ON "audit_events" USING btree ("created_at");--> statement-breakpoint
CREATE INDEX "idx_audit_logs_user_id" ON "audit_logs" USING btree ("user_id");--> statement-breakpoint
CREATE INDEX "idx_audit_logs_action" ON "audit_logs" USING btree ("action");--> statement-breakpoint
CREATE INDEX "idx_audit_logs_created_at" ON "audit_logs" USING btree ("created_at");--> statement-breakpoint
CREATE INDEX "idx_brackets_event_id" ON "brackets" USING btree ("event_id");--> statement-breakpoint
CREATE INDEX "idx_conversation_participants_user_id" ON "conversation_participants" USING btree ("user_id");--> statement-breakpoint
CREATE INDEX "idx_conversation_participants_conv_id" ON "conversation_participants" USING btree ("conversation_id");--> statement-breakpoint
CREATE UNIQUE INDEX "idx_conversation_participants_conv_user" ON "conversation_participants" USING btree ("conversation_id","user_id");--> statement-breakpoint
CREATE INDEX "idx_event_registrations_event_id" ON "event_registrations" USING btree ("event_id");--> statement-breakpoint
CREATE INDEX "idx_event_registrations_athlete_id" ON "event_registrations" USING btree ("athlete_id");--> statement-breakpoint
CREATE INDEX "idx_event_registrations_event_athlete" ON "event_registrations" USING btree ("event_id","athlete_id");--> statement-breakpoint
CREATE INDEX "idx_event_registrations_status" ON "event_registrations" USING btree ("status");--> statement-breakpoint
CREATE INDEX "idx_event_registrations_profile_qr_code" ON "event_registrations" USING btree ("profile_qr_code");--> statement-breakpoint
CREATE INDEX "idx_events_organization_id" ON "events" USING btree ("organization_id");--> statement-breakpoint
CREATE INDEX "idx_events_organizer_id" ON "events" USING btree ("organizer_id");--> statement-breakpoint
CREATE INDEX "idx_events_status" ON "events" USING btree ("status");--> statement-breakpoint
CREATE INDEX "idx_events_start_date" ON "events" USING btree ("start_date");--> statement-breakpoint
CREATE INDEX "idx_match_tables_event_id" ON "match_tables" USING btree ("event_id");--> statement-breakpoint
CREATE INDEX "idx_matches_province" ON "matches" USING btree ("province");--> statement-breakpoint
CREATE INDEX "idx_matches_challenger_id" ON "matches" USING btree ("challenger_id");--> statement-breakpoint
CREATE INDEX "idx_matches_opponent_id" ON "matches" USING btree ("opponent_id");--> statement-breakpoint
CREATE INDEX "idx_matches_referee_id" ON "matches" USING btree ("referee_id");--> statement-breakpoint
CREATE INDEX "idx_matches_status" ON "matches" USING btree ("status");--> statement-breakpoint
CREATE INDEX "idx_matches_created_at" ON "matches" USING btree ("created_at");--> statement-breakpoint
CREATE INDEX "idx_matches_pair_fingerprint_created_at" ON "matches" USING btree ("pair_fingerprint","created_at");--> statement-breakpoint
CREATE INDEX "idx_matches_match_context" ON "matches" USING btree ("match_context");--> statement-breakpoint
CREATE INDEX "idx_matches_tournament_id" ON "matches" USING btree ("tournament_id");--> statement-breakpoint
CREATE INDEX "idx_matches_overrides_match_id" ON "matches" USING btree ("overrides_match_id");--> statement-breakpoint
CREATE INDEX "idx_matches_superseded_by_match_id" ON "matches" USING btree ("superseded_by_match_id");--> statement-breakpoint
CREATE INDEX "idx_messages_conv_created_at" ON "messages" USING btree ("conversation_id","created_at");--> statement-breakpoint
CREATE INDEX "idx_messages_sender_id" ON "messages" USING btree ("sender_id");--> statement-breakpoint
CREATE INDEX "idx_notifications_user_id" ON "notifications" USING btree ("user_id");--> statement-breakpoint
CREATE INDEX "idx_notifications_user_status" ON "notifications" USING btree ("user_id","status");--> statement-breakpoint
CREATE INDEX "idx_notifications_created_at" ON "notifications" USING btree ("created_at");--> statement-breakpoint
CREATE INDEX "idx_referee_certifications_user_id" ON "referee_certifications" USING btree ("user_id");--> statement-breakpoint
CREATE INDEX "idx_referee_certifications_status" ON "referee_certifications" USING btree ("status");--> statement-breakpoint
CREATE INDEX "idx_referee_certifications_org_id" ON "referee_certifications" USING btree ("issuing_organization_id");--> statement-breakpoint
CREATE INDEX "idx_referee_certifications_athlete_id" ON "referee_certifications" USING btree ("athlete_id");--> statement-breakpoint
CREATE INDEX "idx_sanctions_user_status" ON "sanctions" USING btree ("user_id","status");--> statement-breakpoint
CREATE INDEX "idx_tournament_matches_province" ON "tournament_matches" USING btree ("province");--> statement-breakpoint
CREATE INDEX "idx_tournament_matches_bracket_id" ON "tournament_matches" USING btree ("bracket_id");--> statement-breakpoint
CREATE INDEX "idx_tournament_matches_athlete_a_id" ON "tournament_matches" USING btree ("athlete_a_id");--> statement-breakpoint
CREATE INDEX "idx_tournament_matches_athlete_b_id" ON "tournament_matches" USING btree ("athlete_b_id");--> statement-breakpoint
CREATE INDEX "idx_tournament_matches_referee_id" ON "tournament_matches" USING btree ("referee_id");--> statement-breakpoint
CREATE INDEX "idx_tournament_matches_status" ON "tournament_matches" USING btree ("status");--> statement-breakpoint
CREATE INDEX "idx_user_sessions_user_id" ON "user_sessions" USING btree ("user_id");--> statement-breakpoint
CREATE INDEX "idx_user_sessions_user_revoked" ON "user_sessions" USING btree ("user_id","is_revoked");--> statement-breakpoint
CREATE INDEX "idx_user_sessions_created_at" ON "user_sessions" USING btree ("created_at");--> statement-breakpoint
CREATE INDEX "idx_users_province" ON "users" USING btree ("province");--> statement-breakpoint
CREATE UNIQUE INDEX "idx_users_profile_qr_code" ON "users" USING btree ("profile_qr_code");--> statement-breakpoint
CREATE INDEX "idx_users_phone_hash" ON "users" USING btree ("phone_number_hash");--> statement-breakpoint
CREATE UNIQUE INDEX "idx_users_verified_phone_unique" ON "users" USING btree ("phone_number_hash") WHERE "users"."phone_verification_status" = 'VERIFIED' AND "users"."is_active" = true AND "users"."phone_number_hash" IS NOT NULL;--> statement-breakpoint
ALTER TABLE "users" ADD CONSTRAINT "users_profile_qr_code_unique" UNIQUE("profile_qr_code");
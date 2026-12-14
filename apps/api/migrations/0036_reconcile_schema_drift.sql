-- Migration 0036: Reconcile packages/db-schema drift into the migration chain
-- The hand-written migrations (0025-0035) never received several schema objects
-- (location columns, events.organization_id, official_certificates, radar_beacons,
-- schema-named indexes, users.profile_qr_code invariant), so a fresh database
-- produced by this chain was missing tables/columns that the API and the
-- staging seeder insert into (e.g. "column latitude of relation athlete_profiles
-- does not exist"). Everything here is idempotent (IF NOT EXISTS / guarded).

CREATE TABLE IF NOT EXISTS "official_certificates" (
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
  CONSTRAINT "official_certificates_event_id_events_id_fk" FOREIGN KEY ("event_id") REFERENCES "events"("id"),
  CONSTRAINT "official_certificates_recipient_user_id_users_id_fk" FOREIGN KEY ("recipient_user_id") REFERENCES "users"("id"),
  CONSTRAINT "official_certificates_issuer_user_id_users_id_fk" FOREIGN KEY ("issuer_user_id") REFERENCES "users"("id")
);
--> statement-breakpoint

CREATE TABLE IF NOT EXISTS "radar_beacons" (
  "id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "beacon_type" varchar(30) NOT NULL,
  "title" varchar(255) NOT NULL,
  "latitude" real NOT NULL,
  "longitude" real NOT NULL,
  "weight_class" varchar(50),
  "arm_preference" varchar(20),
  "expires_at" timestamp NOT NULL,
  "created_at" timestamp DEFAULT now() NOT NULL,
  CONSTRAINT "radar_beacons_user_id_users_id_fk" FOREIGN KEY ("user_id") REFERENCES "users"("id")
);
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_radar_beacons_expires_at" ON "radar_beacons" ("expires_at");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_radar_beacons_user_id" ON "radar_beacons" ("user_id");
--> statement-breakpoint

ALTER TABLE "athlete_clubs"
  ADD COLUMN IF NOT EXISTS "latitude" real;
--> statement-breakpoint

ALTER TABLE "athlete_clubs"
  ADD COLUMN IF NOT EXISTS "longitude" real;
--> statement-breakpoint

ALTER TABLE "athlete_profiles"
  ADD COLUMN IF NOT EXISTS "latitude" real;
--> statement-breakpoint

ALTER TABLE "athlete_profiles"
  ADD COLUMN IF NOT EXISTS "longitude" real;
--> statement-breakpoint

ALTER TABLE "athlete_profiles"
  ADD COLUMN IF NOT EXISTS "location_visibility" varchar(20) DEFAULT 'AREA' NOT NULL;
--> statement-breakpoint

ALTER TABLE "athlete_profiles"
  ADD COLUMN IF NOT EXISTS "location_fuzz_seed" varchar(64);
--> statement-breakpoint

ALTER TABLE "events"
  ADD COLUMN IF NOT EXISTS "organization_id" uuid;
--> statement-breakpoint

DO $$ BEGIN
  ALTER TABLE "events"
    ADD CONSTRAINT "events_organization_id_organizations_id_fk" FOREIGN KEY ("organization_id") REFERENCES "organizations"("id");
EXCEPTION
  WHEN duplicate_object THEN NULL;
END $$;
--> statement-breakpoint

ALTER TABLE "events"
  ADD COLUMN IF NOT EXISTS "latitude" real;
--> statement-breakpoint

ALTER TABLE "events"
  ADD COLUMN IF NOT EXISTS "longitude" real;
--> statement-breakpoint

ALTER TABLE "informal_events"
  ADD COLUMN IF NOT EXISTS "latitude" real;
--> statement-breakpoint

ALTER TABLE "informal_events"
  ADD COLUMN IF NOT EXISTS "longitude" real;
--> statement-breakpoint

ALTER TABLE "venue_partners"
  ADD COLUMN IF NOT EXISTS "latitude" real;
--> statement-breakpoint

ALTER TABLE "venue_partners"
  ADD COLUMN IF NOT EXISTS "longitude" real;
--> statement-breakpoint

-- users.profile_qr_code is already aligned by 0026 (backfill + default + NOT NULL
-- + unique index); verified during reconciliation, nothing to do here.
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_athlete_profiles_province" ON "athlete_profiles" ("province");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_athlete_profiles_weight_class" ON "athlete_profiles" ("weight_class");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_athlete_profiles_right_elo" ON "athlete_profiles" ("right_arm_elo");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_athlete_profiles_left_elo" ON "athlete_profiles" ("left_arm_elo");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_athlete_profiles_searchable_deleted" ON "athlete_profiles" ("is_searchable", "is_deleted");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_athlete_verifications_athlete_id" ON "athlete_verifications" ("athlete_id");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_athlete_verifications_status" ON "athlete_verifications" ("status");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_audit_events_action" ON "audit_events" ("action");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_audit_events_actor_id" ON "audit_events" ("actor_id");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_audit_events_created_at" ON "audit_events" ("created_at");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_audit_logs_user_id" ON "audit_logs" ("user_id");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_audit_logs_action" ON "audit_logs" ("action");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_audit_logs_created_at" ON "audit_logs" ("created_at");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_brackets_event_id" ON "brackets" ("event_id");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_conversation_participants_user_id" ON "conversation_participants" ("user_id");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_conversation_participants_conv_id" ON "conversation_participants" ("conversation_id");
--> statement-breakpoint

CREATE UNIQUE INDEX IF NOT EXISTS "idx_conversation_participants_conv_user" ON "conversation_participants" ("conversation_id", "user_id");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_event_registrations_event_id" ON "event_registrations" ("event_id");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_event_registrations_athlete_id" ON "event_registrations" ("athlete_id");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_events_organization_id" ON "events" ("organization_id");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_events_organizer_id" ON "events" ("organizer_id");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_events_status" ON "events" ("status");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_events_start_date" ON "events" ("start_date");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_matches_challenger_id" ON "matches" ("challenger_id");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_matches_opponent_id" ON "matches" ("opponent_id");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_matches_referee_id" ON "matches" ("referee_id");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_matches_created_at" ON "matches" ("created_at");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_messages_conv_created_at" ON "messages" ("conversation_id", "created_at");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_messages_sender_id" ON "messages" ("sender_id");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_notifications_user_id" ON "notifications" ("user_id");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_notifications_user_status" ON "notifications" ("user_id", "status");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_notifications_created_at" ON "notifications" ("created_at");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_referee_certifications_user_id" ON "referee_certifications" ("user_id");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_referee_certifications_status" ON "referee_certifications" ("status");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_sanctions_user_status" ON "sanctions" ("user_id", "status");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_tournament_matches_bracket_id" ON "tournament_matches" ("bracket_id");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_tournament_matches_athlete_a_id" ON "tournament_matches" ("athlete_a_id");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_tournament_matches_athlete_b_id" ON "tournament_matches" ("athlete_b_id");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_tournament_matches_referee_id" ON "tournament_matches" ("referee_id");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_tournament_matches_status" ON "tournament_matches" ("status");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_user_sessions_user_id" ON "user_sessions" ("user_id");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_user_sessions_user_revoked" ON "user_sessions" ("user_id", "is_revoked");
--> statement-breakpoint

CREATE INDEX IF NOT EXISTS "idx_user_sessions_created_at" ON "user_sessions" ("created_at");


import { sql } from "drizzle-orm";
import { pgTable, text, timestamp, integer, boolean, uuid, jsonb, real, varchar, numeric, uniqueIndex, index } from "drizzle-orm/pg-core";

export const users = pgTable("users", {
  id: uuid("id").primaryKey().defaultRandom(),
  email: varchar("email", { length: 255 }).notNull().unique(),
  username: varchar("username", { length: 100 }).notNull().unique(),
  passwordHash: text("password_hash").notNull(),
  role: varchar("role", { length: 50 }).notNull().default("ATHLETE"),
  fullName: varchar("full_name", { length: 255 }).notNull(),
  profileQrCode: varchar("profile_qr_code", { length: 255 })
    .notNull()
    .unique()
    .default(sql`'ARMSPHERE-ATHLETE-QR:' || gen_random_uuid()::text`),
  isActive: boolean("is_active").notNull().default(true),
  mfaSecret: text("mfa_secret"),
  mfaEnabled: boolean("mfa_enabled").notNull().default(false),
  mfaRecoveryCodes: text("mfa_recovery_codes"),
  googleId: varchar("google_id", { length: 255 }),
  appleId: varchar("apple_id", { length: 255 }),
  regionalCoverage: varchar("regional_coverage", { length: 100 }),
  province: varchar("province", { length: 100 }),
  phoneNumberE164: varchar("phone_number_e164", { length: 20 }),
  phoneNumberHash: varchar("phone_number_hash", { length: 64 }),
  phoneVerificationStatus: varchar("phone_verification_status", { length: 30 }).notNull().default("UNVERIFIED"),
  phoneVerifiedAt: timestamp("phone_verified_at"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
}, (table) => {
  return {
    provinceIdx: index("idx_users_province").on(table.province),
    profileQrCodeIdx: uniqueIndex("idx_users_profile_qr_code").on(table.profileQrCode),
    phoneHashIdx: index("idx_users_phone_hash").on(table.phoneNumberHash),
    verifiedPhoneUniqueIdx: uniqueIndex("idx_users_verified_phone_unique")
      .on(table.phoneNumberHash)
      .where(sql`${table.phoneVerificationStatus} = 'VERIFIED' AND ${table.isActive} = true AND ${table.phoneNumberHash} IS NOT NULL`),
  };
});

export const phoneOtpChallenges = pgTable("phone_otp_challenges", {
  id: uuid("id").primaryKey().defaultRandom(),
  userId: uuid("user_id").references(() => users.id),
  phoneE164: varchar("phone_e164", { length: 20 }).notNull(),
  phoneHash: varchar("phone_hash", { length: 64 }).notNull(),
  purpose: varchar("purpose", { length: 32 }).notNull().default("VERIFY_PHONE"),
  otpSalt: varchar("otp_salt", { length: 64 }).notNull(),
  otpHash: varchar("otp_hash", { length: 128 }).notNull(),
  attempts: integer("attempts").notNull().default(0),
  maxAttempts: integer("max_attempts").notNull().default(5),
  expiresAt: timestamp("expires_at").notNull(),
  consumedAt: timestamp("consumed_at"),
  providerMessageId: varchar("provider_message_id", { length: 255 }),
  providerStatus: varchar("provider_status", { length: 50 }).notNull().default("DISPATCHED"),
  installId: varchar("install_id", { length: 128 }),
  ipAddress: varchar("ip_address", { length: 64 }),
  createdAt: timestamp("created_at").notNull().defaultNow(),
}, (table) => ({
  phoneHashIdx: index("idx_phone_otp_challenges_phone_hash").on(table.phoneHash),
  userIdIdx: index("idx_phone_otp_challenges_user_id").on(table.userId),
  expiresAtIdx: index("idx_phone_otp_challenges_expires_at").on(table.expiresAt),
}));

export const userDeviceBindings = pgTable("user_device_bindings", {
  id: uuid("id").primaryKey().defaultRandom(),
  userId: uuid("user_id").references(() => users.id).notNull(),
  installId: varchar("install_id", { length: 128 }).notNull(),
  platform: varchar("platform", { length: 32 }).notNull().default("unknown"),
  attestationSignal: varchar("attestation_signal", { length: 128 }),
  riskScore: integer("risk_score").notNull().default(0),
  lastSeenAt: timestamp("last_seen_at").notNull().defaultNow(),
  revokedAt: timestamp("revoked_at"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
}, (table) => ({
  userInstallUniqueIdx: uniqueIndex("idx_user_device_bindings_user_install").on(table.userId, table.installId),
  installIdIdx: index("idx_user_device_bindings_install_id").on(table.installId),
}));

export const userSessions = pgTable("user_sessions", {
  id: uuid("id").primaryKey().defaultRandom(),
  userId: uuid("user_id").references(() => users.id).notNull(),
  tokenFamily: uuid("token_family").notNull(),
  refreshTokenHash: text("refresh_token_hash").notNull(),
  isRevoked: boolean("is_revoked").notNull().default(false),
  expiresAt: timestamp("expires_at").notNull(),
  ipAddress: varchar("ip_address", { length: 45 }),
  userAgent: text("user_agent"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
}, (table) => ({
  userIdIdx: index("idx_user_sessions_user_id").on(table.userId),
  userRevokedIdx: index("idx_user_sessions_user_revoked").on(table.userId, table.isRevoked),
  createdAtIdx: index("idx_user_sessions_created_at").on(table.createdAt),
}));

export const auditLogs = pgTable("audit_logs", {
  id: uuid("id").primaryKey().defaultRandom(),
  userId: uuid("user_id").references(() => users.id),
  action: varchar("action", { length: 255 }).notNull(),
  details: jsonb("details"),
  ipAddress: varchar("ip_address", { length: 45 }),
  userAgent: text("user_agent"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
}, (table) => ({
  userIdIdx: index("idx_audit_logs_user_id").on(table.userId),
  actionIdx: index("idx_audit_logs_action").on(table.action),
  createdAtIdx: index("idx_audit_logs_created_at").on(table.createdAt),
}));

export const athleteProfiles = pgTable("athlete_profiles", {
  id: uuid("id").primaryKey().defaultRandom(),
  userId: uuid("user_id").references(() => users.id).notNull().unique(),
  displayName: varchar("display_name", { length: 255 }).notNull(),
  biography: text("biography"),
  province: varchar("province", { length: 100 }).notNull(),
  city: varchar("city", { length: 100 }).notNull(),
  clubId: uuid("club_id").references(() => athleteClubs.id),
  handedness: varchar("handedness", { length: 50 }).notNull(),
  dominantArm: varchar("dominant_arm", { length: 50 }).notNull(),
  dateOfBirth: timestamp("date_of_birth").notNull(),
  gender: varchar("gender", { length: 50 }).notNull(),
  weightClass: varchar("weight_class", { length: 50 }).notNull(),
  height: real("height"),
  weight: real("weight"),
  reach: real("reach"),
  profilePhoto: text("profile_photo"),
  leftArmElo: integer("left_arm_elo").notNull().default(1000),
  rightArmElo: integer("right_arm_elo").notNull().default(1000),
  overallLeftArmElo: integer("overall_left_arm_elo").notNull().default(1000),
  overallRightArmElo: integer("overall_right_arm_elo").notNull().default(1000),
  leftArmConfidence: real("left_arm_confidence").notNull().default(1),
  rightArmConfidence: real("right_arm_confidence").notNull().default(1),
  profileVisibility: varchar("profile_visibility", { length: 20 }).notNull().default("PUBLIC"),
  isSearchable: boolean("is_searchable").notNull().default(true),
  isDeleted: boolean("is_deleted").notNull().default(false),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
  deletedAt: timestamp("deleted_at"),
  stripeCustomerId: varchar("stripe_customer_id", { length: 255 }),
  latitude: real("latitude"),
  longitude: real("longitude"),
  locationVisibility: varchar("location_visibility", { length: 20 }).notNull().default("AREA"),
  locationFuzzSeed: varchar("location_fuzz_seed", { length: 64 }),
  profileQrCode: varchar("profile_qr_code", { length: 255 }),
}, (table) => ({
  provinceIdx: index("idx_athlete_profiles_province").on(table.province),
  weightClassIdx: index("idx_athlete_profiles_weight_class").on(table.weightClass),
  rightEloIdx: index("idx_athlete_profiles_right_elo").on(table.rightArmElo),
  leftEloIdx: index("idx_athlete_profiles_left_elo").on(table.leftArmElo),
  overallRightEloIdx: index("idx_athlete_profiles_overall_right_elo").on(table.overallRightArmElo),
  overallLeftEloIdx: index("idx_athlete_profiles_overall_left_elo").on(table.overallLeftArmElo),
  searchableDeletedIdx: index("idx_athlete_profiles_searchable_deleted").on(table.isSearchable, table.isDeleted),
  profileQrCodeIdx: index("idx_athlete_profiles_profile_qr_code").on(table.profileQrCode),
}));

export const athleteClubs = pgTable("athlete_clubs", {
  id: uuid("id").primaryKey().defaultRandom(),
  name: varchar("name", { length: 255 }).notNull(),
  city: varchar("city", { length: 100 }).notNull(),
  province: varchar("province", { length: 100 }).notNull(),
  latitude: real("latitude"),
  longitude: real("longitude"),
  isDeleted: boolean("is_deleted").notNull().default(false),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const athleteVerifications = pgTable("athlete_verifications", {
  id: uuid("id").primaryKey().defaultRandom(),
  athleteId: uuid("athlete_id").references(() => users.id).notNull(),
  status: varchar("status", { length: 50 }).notNull().default("UNVERIFIED"),
  reviewerId: uuid("reviewer_id").references(() => users.id),
  rejectionReason: text("rejection_reason"),
  cnicHash: varchar("cnic_hash", { length: 64 }),
  cnicLast4: varchar("cnic_last4", { length: 4 }),
  submittedFullName: varchar("submitted_full_name", { length: 255 }),
  submittedDateOfBirth: timestamp("submitted_date_of_birth"),
  profileNameSnapshot: varchar("profile_name_snapshot", { length: 255 }),
  nameDiscrepancyFlag: boolean("name_discrepancy_flag").notNull().default(false),
  duplicateCandidateIds: jsonb("duplicate_candidate_ids"),
  cnicDocumentId: uuid("cnic_document_id"),
  selfieDocumentId: uuid("selfie_document_id"),
  ocrExtractedPayload: jsonb("ocr_extracted_payload"),
  submittedAt: timestamp("submitted_at"),
  reviewedAt: timestamp("reviewed_at"),
  resubmissionRequestedFields: jsonb("resubmission_requested_fields"),
  imagesPurgedAt: timestamp("images_purged_at"),
  imagesPurgeReason: varchar("images_purge_reason", { length: 120 }),
  privacyConsentAt: timestamp("privacy_consent_at"),
  privacyPolicyVersion: varchar("privacy_policy_version", { length: 32 }),
  reviewVersion: integer("review_version").notNull().default(0),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
}, (table) => ({
  athleteIdIdx: index("idx_athlete_verifications_athlete_id").on(table.athleteId),
  statusIdx: index("idx_athlete_verifications_status").on(table.status),
  // Unique active/verified CNIC across accounts; allows same-account resubmission once REJECTED / NEEDS_RESUBMISSION.
  activeCnicUniqueIdx: uniqueIndex("idx_athlete_verifications_active_cnic_unique")
    .on(table.cnicHash)
    .where(sql`${table.cnicHash} IS NOT NULL AND ${table.status} IN ('PENDING_REVIEW', 'PENDING', 'VERIFIED')`),
  // Explicitly non-unique DOB lookup index to flag potential duplicate candidates for Admin review (never auto-reject).
  submittedDobIdx: index("idx_athlete_verifications_submitted_dob").on(table.submittedDateOfBirth),
}));

export const athleteDocuments = pgTable("athlete_documents", {
  id: uuid("id").primaryKey().defaultRandom(),
  athleteId: uuid("athlete_id").references(() => users.id).notNull(),
  documentType: varchar("document_type", { length: 100 }).notNull(),
  fileKey: varchar("file_key", { length: 512 }).notNull(),
  bucketName: varchar("bucket_name", { length: 100 }).notNull(),
  sha256Hash: varchar("sha256_hash", { length: 64 }).notNull(),
  mimeType: varchar("mime_type", { length: 100 }),
  sizeBytes: integer("size_bytes"),
  retentionPolicy: varchar("retention_policy", { length: 64 }).notNull().default("PURGE_ON_FINAL_DECISION"),
  isDeleted: boolean("is_deleted").notNull().default(false),
  deletedAt: timestamp("deleted_at"),
  deletedReason: varchar("deleted_reason", { length: 120 }),
  storagePurgedAt: timestamp("storage_purged_at"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
}, (table) => ({
  athleteDocIdx: index("idx_athlete_documents_athlete_id").on(table.athleteId),
  activeDocIdx: index("idx_athlete_documents_active").on(table.athleteId, table.isDeleted),
}));

export const athleteBiometrics = pgTable("athlete_biometrics", {
  id: uuid("id").primaryKey().defaultRandom(),
  athleteId: uuid("athlete_id").references(() => users.id).notNull(),
  handLength: real("hand_length"),
  handWidth: real("hand_width"),
  palmLength: real("palm_length"),
  armSpan: real("arm_span"),
  forearmCircumference: real("forearm_circumference"),
  bicepCircumference: real("bicep_circumference"),
  canonicalUnit: varchar("canonical_unit", { length: 10 }).notNull().default("cm"),
  verificationStatus: varchar("verification_status", { length: 40 }).notNull().default("SELF_REPORTED"),
  measurementSource: varchar("measurement_source", { length: 40 }).notNull().default("SELF_REPORTED"),
  verifiedBy: uuid("verified_by").references(() => users.id),
  verifiedAt: timestamp("verified_at"),
  verifiedEventId: uuid("verified_event_id"),
  version: integer("version").notNull().default(1),
  lastIdempotencyKey: varchar("last_idempotency_key", { length: 255 }),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const athleteBiometricHistory = pgTable("athlete_biometric_history", {
  id: uuid("id").primaryKey().defaultRandom(),
  athleteId: uuid("athlete_id").references(() => users.id).notNull(),
  fieldName: varchar("field_name", { length: 64 }).notNull(),
  previousValue: real("previous_value"),
  newValue: real("new_value"),
  canonicalUnit: varchar("canonical_unit", { length: 10 }).notNull().default("cm"),
  source: varchar("source", { length: 40 }).notNull().default("SELF_REPORTED"),
  verificationStatus: varchar("verification_status", { length: 40 }).notNull().default("SELF_REPORTED"),
  updatedBy: uuid("updated_by").references(() => users.id).notNull(),
  verifiedByOfficialId: uuid("verified_by_official_id").references(() => users.id),
  eventId: uuid("event_id"),
  idempotencyKey: varchar("idempotency_key", { length: 255 }),
  createdAt: timestamp("created_at").notNull().defaultNow(),
}, (table) => ({
  athleteCreatedIdx: index("idx_athlete_biometric_history_athlete_created").on(table.athleteId, table.createdAt),
  idempotencyIdx: index("idx_athlete_biometric_history_idem").on(table.athleteId, table.idempotencyKey),
}));

export const athleteMeasurements = pgTable("athlete_measurements", {
  id: uuid("id").primaryKey().defaultRandom(),
  athleteId: uuid("athlete_id").references(() => users.id).notNull(),
  height: real("height"),
  weight: real("weight"),
  reach: real("reach"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const athleteSocialLinks = pgTable("athlete_social_links", {
  id: uuid("id").primaryKey().defaultRandom(),
  athleteId: uuid("athlete_id").references(() => users.id).notNull(),
  instagram: varchar("instagram", { length: 255 }),
  youtube: varchar("youtube", { length: 255 }),
  facebook: varchar("facebook", { length: 255 }),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const athleteProfileHistory = pgTable("athlete_profile_history", {
  id: uuid("id").primaryKey().defaultRandom(),
  athleteId: uuid("athlete_id").references(() => users.id).notNull(),
  changedBy: uuid("changed_by").references(() => users.id).notNull(),
  oldData: jsonb("old_data"),
  newData: jsonb("new_data"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
});

export const authTokens = pgTable("auth_tokens", {
  id: uuid("id").primaryKey().defaultRandom(),
  userId: uuid("user_id").references(() => users.id).notNull(),
  tokenHash: text("token_hash").notNull(),
  tokenType: varchar("token_type", { length: 50 }).notNull(),
  expiresAt: timestamp("expires_at").notNull(),
  usedAt: timestamp("used_at"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
});

export const auditEvents = pgTable("audit_events", {
  id: uuid("id").primaryKey().defaultRandom(),
  eventId: uuid("event_id").notNull(),
  parentHash: varchar("parent_hash", { length: 64 }).notNull(),
  eventHash: varchar("event_hash", { length: 64 }).notNull(),
  actorId: uuid("actor_id").references(() => users.id),
  entityType: varchar("entity_type", { length: 100 }).notNull(),
  entityId: uuid("entity_id").notNull(),
  action: varchar("action", { length: 255 }).notNull(),
  payload: jsonb("payload"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
}, (table) => ({
  actionIdx: index("idx_audit_events_action").on(table.action),
  actorIdIdx: index("idx_audit_events_actor_id").on(table.actorId),
  createdAtIdx: index("idx_audit_events_created_at").on(table.createdAt),
}));

export const venuePartners = pgTable("venue_partners", {
  id: uuid("id").primaryKey().defaultRandom(),
  name: varchar("name", { length: 255 }).notNull(),
  city: varchar("city", { length: 100 }).notNull(),
  province: varchar("province", { length: 100 }).notNull(),
  address: text("address").notNull(),
  contactInfo: varchar("contact_info", { length: 255 }),
  description: text("description"),
  logoUrl: varchar("logo_url", { length: 1024 }),
  ownerUserId: uuid("owner_user_id").references(() => users.id),
  isVerified: boolean("is_verified").notNull().default(false),
  latitude: real("latitude"),
  longitude: real("longitude"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const rankingSnapshots = pgTable("ranking_snapshots", {
  id: uuid("id").primaryKey().defaultRandom(),
  athleteId: uuid("athlete_id").references(() => athleteProfiles.id).notNull(),
  snapshotType: varchar("snapshot_type", { length: 50 }).notNull(),
  arm: varchar("arm", { length: 5 }).notNull(),
  division: varchar("division", { length: 50 }).notNull(),
  weightClass: varchar("weight_class", { length: 50 }).notNull(),
  eloRating: integer("elo_rating").notNull(),
  rank: integer("rank").notNull(),
  previousRank: integer("previous_rank"),
  rankMovement: varchar("rank_movement", { length: 20 }).notNull().default("UNCHANGED"),
  snapshotDate: timestamp("snapshot_date").notNull(),
  createdAt: timestamp("created_at").notNull().defaultNow(),
});

export const payments = pgTable("payments", {
  id: uuid("id").primaryKey().defaultRandom(),
  eventRegistrationId: uuid("event_registration_id").references(() => eventRegistrations.id).notNull(),
  amountCents: integer("amount_cents").notNull(),
  currency: varchar("currency", { length: 10 }).notNull().default("CAD"),
  stripePaymentIntentId: varchar("stripe_payment_intent_id", { length: 255 }).notNull(),
  status: varchar("status", { length: 50 }).notNull().default("PENDING"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const manualPaymentSubmissions = pgTable("manual_payment_submissions", {
  id: uuid("id").primaryKey().defaultRandom(),
  eventId: uuid("event_id").references(() => events.id, { onDelete: "cascade" }).notNull(),
  organizationId: uuid("organization_id").references(() => organizations.id, { onDelete: "set null" }),
  scopeKey: varchar("scope_key", { length: 80 }).notNull(),
  registrationId: uuid("registration_id").references(() => eventRegistrations.id, { onDelete: "cascade" }).notNull(),
  athleteId: uuid("athlete_id").references(() => athleteProfiles.id, { onDelete: "cascade" }).notNull(),
  userId: uuid("user_id").references(() => users.id, { onDelete: "cascade" }).notNull(),
  paymentMethod: varchar("payment_method", { length: 32 }).notNull(),
  amountPkr: integer("amount_pkr").notNull(),
  currency: varchar("currency", { length: 10 }).notNull().default("PKR"),
  rawReference: varchar("raw_reference", { length: 160 }),
  normalizedReference: varchar("normalized_reference", { length: 160 }),
  receiptBucket: varchar("receipt_bucket", { length: 120 }),
  receiptFileKey: varchar("receipt_file_key", { length: 512 }),
  receiptMimeType: varchar("receipt_mime_type", { length: 64 }),
  receiptSizeBytes: integer("receipt_size_bytes"),
  receiptSha256: varchar("receipt_sha256", { length: 64 }),
  status: varchar("status", { length: 40 }).notNull().default("PENDING_VERIFICATION"),
  rejectionReason: text("rejection_reason"),
  reviewedByUserId: uuid("reviewed_by_user_id").references(() => users.id, { onDelete: "set null" }),
  reviewedAt: timestamp("reviewed_at"),
  cashCollectedByUserId: uuid("cash_collected_by_user_id").references(() => users.id, { onDelete: "set null" }),
  cashCollectedAt: timestamp("cash_collected_at"),
  reviewVersion: integer("review_version").notNull().default(0),
  submittedAt: timestamp("submitted_at").notNull().defaultNow(),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
}, (table) => ({
  eventIdIdx: index("idx_manual_payment_submissions_event_id").on(table.eventId),
  registrationIdIdx: index("idx_manual_payment_submissions_registration_id").on(table.registrationId),
  statusIdx: index("idx_manual_payment_submissions_status").on(table.status),
  // Blocks duplicate electronic transfer references within the same org (or event when organizationId is NULL)
  // while another submission is PENDING_VERIFICATION or VERIFIED. Allows resubmission after REJECTED.
  activeRefUniqueIdx: uniqueIndex("idx_manual_payment_submissions_active_ref_unique")
    .on(table.scopeKey, table.paymentMethod, table.normalizedReference)
    .where(sql`${table.normalizedReference} IS NOT NULL AND ${table.status} IN ('PENDING_VERIFICATION', 'VERIFIED')`),
  // Prevents concurrent duplicate active submissions for the same registration while allowing resubmission after REJECTED.
  activeRegUniqueIdx: uniqueIndex("idx_manual_payment_submissions_active_reg_unique")
    .on(table.registrationId)
    .where(sql`${table.status} IN ('PENDING_VERIFICATION', 'CASH_DUE_AT_VENUE', 'VERIFIED')`),
}));

export const eventRegistrations = pgTable("event_registrations", {
  id: uuid("id").primaryKey().defaultRandom(),
  eventId: uuid("event_id").references(() => events.id).notNull(),
  athleteId: uuid("athlete_id").references(() => athleteProfiles.id).notNull(),
  division: varchar("division", { length: 50 }).notNull(),
  weightClass: varchar("weight_class", { length: 50 }).notNull(),
  arm: varchar("arm", { length: 10 }).notNull(),
  status: varchar("status", { length: 50 }).notNull().default("PENDING"),
  notes: text("notes"),
  approvedBy: uuid("approved_by").references(() => users.id),
  paymentConfirmedByOrganizer: boolean("payment_confirmed_by_organizer").notNull().default(false),
  paymentConfirmedAt: timestamp("payment_confirmed_at"),
  paymentStatus: varchar("payment_status", { length: 40 }),
  paymentAmountPkr: integer("payment_amount_pkr"),
  guestCount: integer("guest_count").notNull().default(0),
  profileQrCode: varchar("profile_qr_code", { length: 255 }),
  athleteFullName: varchar("athlete_full_name", { length: 255 }),
  checkedInAt: timestamp("checked_in_at"),
  checkedInBy: uuid("checked_in_by").references(() => users.id),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
}, (table) => ({
  eventIdIdx: index("idx_event_registrations_event_id").on(table.eventId),
  athleteIdIdx: index("idx_event_registrations_athlete_id").on(table.athleteId),
  eventAthleteIdx: index("idx_event_registrations_event_athlete").on(table.eventId, table.athleteId),
  // Enforces one active registration per (event, athlete) even under concurrent requests.
  activeEventAthleteUniqueIdx: uniqueIndex("idx_event_registrations_active_event_athlete_unique")
    .on(table.eventId, table.athleteId)
    .where(sql`${table.status} NOT IN ('REJECTED', 'CANCELLED', 'WITHDRAWN')`),
  statusIdx: index("idx_event_registrations_status").on(table.status),
  profileQrCodeIdx: index("idx_event_registrations_profile_qr_code").on(table.profileQrCode),
}));

export const processedStripeEvents = pgTable("processed_stripe_events", {
  id: varchar("id", { length: 255 }).primaryKey(),
  createdAt: timestamp("created_at").notNull().defaultNow(),
});

export const ticketTypes = pgTable("ticket_types", {
  id: uuid("id").primaryKey().defaultRandom(),
  eventId: uuid("event_id").references(() => events.id).notNull(),
  name: varchar("name", { length: 255 }).notNull(),
  priceCents: integer("price_cents").notNull(),
  quantityAvailable: integer("quantity_available").notNull(),
  quantitySold: integer("quantity_sold").notNull().default(0),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const tickets = pgTable("tickets", {
  id: uuid("id").primaryKey().defaultRandom(),
  ticketTypeId: uuid("ticket_type_id").references(() => ticketTypes.id).notNull(),
  purchaserUserId: uuid("purchaser_user_id").references(() => users.id).notNull(),
  stripePaymentIntentId: varchar("stripe_payment_intent_id", { length: 255 }),
  status: varchar("status", { length: 50 }).notNull().default("PENDING"),
  purchasedAt: timestamp("purchased_at").notNull().defaultNow(),
  confirmationCode: varchar("confirmation_code", { length: 255 }).notNull().unique(),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const organizations = pgTable("organizations", {
  id: uuid("id").primaryKey().defaultRandom(),
  name: varchar("name", { length: 255 }).notNull(),
  slug: varchar("slug", { length: 255 }).notNull().unique(),
  accessCodeHash: text("access_code_hash").notNull(),
  presidentName: varchar("president_name", { length: 255 }),
  foundationDate: timestamp("foundation_date"),
  province: varchar("province", { length: 100 }).notNull(),
  city: varchar("city", { length: 100 }),
  country: varchar("country", { length: 50 }).notNull().default("PK"),
  contactEmail: varchar("contact_email", { length: 255 }),
  contactPhone: varchar("contact_phone", { length: 50 }),
  websiteUrl: varchar("website_url", { length: 1024 }),
  logoUrl: text("logo_url"),
  abbreviation: varchar("abbreviation", { length: 16 }),
  bio: text("bio"),
  socialHandle: varchar("social_handle", { length: 160 }),
  socialLinks: jsonb("social_links").$type<Record<string, string>>(),
  sanctioningBody: varchar("sanctioning_body", { length: 255 }).default("WAF / IFA Affiliated"),
  status: varchar("status", { length: 50 }).notNull().default("APPROVED"),
  isOnboarded: boolean("is_onboarded").notNull().default(false),
  onboardingCompletedAt: timestamp("onboarding_completed_at"),
  pkrPaymentConfig: jsonb("pkr_payment_config"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const events = pgTable("events", {
  id: uuid("id").primaryKey().defaultRandom(),
  name: varchar("name", { length: 255 }).notNull(),
  startDate: timestamp("start_date").notNull(),
  endDate: timestamp("end_date").notNull(),
  registrationStart: timestamp("registration_start").notNull(),
  registrationEnd: timestamp("registration_end").notNull(),
  province: varchar("province", { length: 100 }).notNull(),
  city: varchar("city", { length: 100 }).notNull(),
  venue: varchar("venue", { length: 255 }).notNull(),
  capacity: integer("capacity").notNull(),
  registrationFeeCents: integer("registration_fee_cents"),
  entryFeePkr: integer("entry_fee_pkr"),
  status: varchar("status", { length: 50 }).notNull().default("DRAFT"),
  paymentQrImageUrl: varchar("payment_qr_image_url", { length: 1024 }),
  organizerId: uuid("organizer_id").references(() => users.id),
  organizationId: uuid("organization_id").references(() => organizations.id),
  paymentMethod: varchar("payment_method", { length: 50 }).notNull().default("STRIPE"),
  pkrPaymentConfig: jsonb("pkr_payment_config"),
  step1Config: jsonb("step1_config"),
  scheduleMilestones: jsonb("schedule_milestones"),
  latitude: real("latitude"),
  longitude: real("longitude"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
}, (table) => ({
  organizationIdIdx: index("idx_events_organization_id").on(table.organizationId),
  organizerIdIdx: index("idx_events_organizer_id").on(table.organizerId),
  statusIdx: index("idx_events_status").on(table.status),
  startDateIdx: index("idx_events_start_date").on(table.startDate),
}));

export const announcements = pgTable("announcements", {
  id: uuid("id").primaryKey().defaultRandom(),
  title: varchar("title", { length: 255 }).notNull(),
  content: text("content").notNull(),
  scope: varchar("scope", { length: 50 }).notNull(),
  scopeId: varchar("scope_id", { length: 255 }),
  createdById: uuid("created_by_id").references(() => users.id).notNull(),
  isPinned: boolean("is_pinned").notNull().default(false),
  isArchived: boolean("is_archived").notNull().default(false),
  scheduledFor: timestamp("scheduled_for"),
  publishedAt: timestamp("published_at"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const matches = pgTable("matches", {
  id: uuid("id").primaryKey().defaultRandom(),
  challengerId: uuid("challenger_id").references(() => athleteProfiles.id).notNull(),
  opponentId: uuid("opponent_id").references(() => athleteProfiles.id).notNull(),
  arm: varchar("arm", { length: 5 }).notNull(),
  refereeId: uuid("referee_id").references(() => users.id),
  winnerId: uuid("winner_id").references(() => athleteProfiles.id).notNull(),
  scoreLine: varchar("score_line", { length: 10 }).notNull(),
  status: varchar("status", { length: 50 }).notNull().default("DRAFT"),
  verificationTier: varchar("verification_tier", { length: 32 }).notNull().default("OFFICIAL_SANCTIONED"),
  initiatedByUserId: uuid("initiated_by_user_id").references(() => users.id),
  awaitingActionByUserId: uuid("awaiting_action_by_user_id").references(() => users.id),
  lastProposalByUserId: uuid("last_proposal_by_user_id").references(() => users.id),
  lastProposalNote: text("last_proposal_note"),
  formatRounds: integer("format_rounds"),
  counterRound: integer("counter_round").notNull().default(0),
  expiresAt: timestamp("expires_at"),
  peerConfirmedAt: timestamp("peer_confirmed_at"),
  evidenceUrl: varchar("evidence_url", { length: 1024 }),
  idempotencyKey: varchar("idempotency_key", { length: 255 }).unique(),
  province: varchar("province", { length: 100 }),
  matchContext: varchar("match_context", { length: 32 }).notNull().default("STANDALONE"),
  tournamentId: uuid("tournament_id").references(() => events.id),
  divisionKey: varchar("division_key", { length: 120 }),
  roundNumber: integer("round_number"),
  tournamentBoutId: varchar("tournament_bout_id", { length: 120 }),
  teamChallengeBoutId: varchar("team_challenge_bout_id", { length: 120 }),
  pairFingerprint: varchar("pair_fingerprint", { length: 160 }),
  athleteAEloBefore: integer("athlete_a_elo_before"),
  athleteAEloAfter: integer("athlete_a_elo_after"),
  athleteAEloDelta: integer("athlete_a_elo_delta"),
  athleteBEloBefore: integer("athlete_b_elo_before"),
  athleteBEloAfter: integer("athlete_b_elo_after"),
  athleteBEloDelta: integer("athlete_b_elo_delta"),
  overridesMatchId: uuid("overrides_match_id"),
  supersededByMatchId: uuid("superseded_by_match_id"),
  overrideReason: text("override_reason"),
  overriddenAt: timestamp("overridden_at"),
  overriddenByUserId: uuid("overridden_by_user_id").references(() => users.id),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
  verifiedAt: timestamp("verified_at"),
}, (table) => {
  return {
    provinceIdx: index("idx_matches_province").on(table.province),
    challengerIdIdx: index("idx_matches_challenger_id").on(table.challengerId),
    opponentIdIdx: index("idx_matches_opponent_id").on(table.opponentId),
    refereeIdIdx: index("idx_matches_referee_id").on(table.refereeId),
    statusIdx: index("idx_matches_status").on(table.status),
    verificationTierIdx: index("idx_matches_verification_tier").on(table.verificationTier),
    awaitingActionIdx: index("idx_matches_awaiting_action_by_user_id").on(table.awaitingActionByUserId),
    createdAtIdx: index("idx_matches_created_at").on(table.createdAt),
    pairFingerprintIdx: index("idx_matches_pair_fingerprint_created_at").on(table.pairFingerprint, table.createdAt),
    matchContextIdx: index("idx_matches_match_context").on(table.matchContext),
    tournamentIdIdx: index("idx_matches_tournament_id").on(table.tournamentId),
    overridesMatchIdIdx: index("idx_matches_overrides_match_id").on(table.overridesMatchId),
    supersededByMatchIdIdx: index("idx_matches_superseded_by_match_id").on(table.supersededByMatchId),
  };
});

export const disputes = pgTable("disputes", {
  id: uuid("id").primaryKey().defaultRandom(),
  matchId: uuid("match_id"),
  creatorId: uuid("creator_id").references(() => users.id).notNull(),
  title: varchar("title", { length: 255 }).notNull(),
  description: text("description").notNull(),
  status: varchar("status", { length: 50 }).notNull().default("OPEN"),
  resolutionDetails: text("resolution_details"),
  assignedReviewerId: uuid("assigned_reviewer_id").references(() => users.id),
  province: varchar("province", { length: 100 }),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const disputeEvidence = pgTable("dispute_evidence", {
  id: uuid("id").primaryKey().defaultRandom(),
  disputeId: uuid("dispute_id").references(() => disputes.id).notNull(),
  submitterId: uuid("submitter_id").references(() => users.id).notNull(),
  fileUrl: text("file_url").notNull(),
  fileType: varchar("file_type", { length: 50 }).notNull(),
  sha256Hash: varchar("sha256_hash", { length: 64 }).notNull(),
  virusScanned: boolean("virus_scanned").notNull().default(false),
  virusScanResult: varchar("virus_scan_result", { length: 50 }).notNull().default("PENDING"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
});

export const disputeComments = pgTable("dispute_comments", {
  id: uuid("id").primaryKey().defaultRandom(),
  disputeId: uuid("dispute_id").references(() => disputes.id).notNull(),
  authorId: uuid("author_id").references(() => users.id).notNull(),
  comment: text("comment").notNull(),
  createdAt: timestamp("created_at").notNull().defaultNow(),
});

export const sanctions = pgTable("sanctions", {
  id: uuid("id").primaryKey().defaultRandom(),
  userId: uuid("user_id").references(() => users.id).notNull(),
  type: varchar("type", { length: 50 }).notNull(),
  reason: text("reason").notNull(),
  issuedById: uuid("issued_by_id").references(() => users.id).notNull(),
  startsAt: timestamp("starts_at").notNull(),
  endsAt: timestamp("ends_at"),
  status: varchar("status", { length: 50 }).notNull().default("ACTIVE"),
  province: varchar("province", { length: 100 }),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
}, (table) => ({
  userStatusIdx: index("idx_sanctions_user_status").on(table.userId, table.status),
}));

export const blockedUsers = pgTable("blocked_users", {
  id: uuid("id").primaryKey().defaultRandom(),
  blockerId: uuid("blocker_id").references(() => athleteProfiles.id).notNull(),
  blockedId: uuid("blocked_id").references(() => athleteProfiles.id).notNull(),
  createdAt: timestamp("created_at").notNull().defaultNow(),
});

export const eloLedger = pgTable("elo_ledger", {
  id: uuid("id").primaryKey().defaultRandom(),
  matchId: uuid("match_id").references(() => matches.id).notNull(),
  athleteId: uuid("athlete_id").references(() => athleteProfiles.id).notNull(),
  arm: varchar("arm", { length: 5 }).notNull(),
  previousElo: integer("previous_elo").notNull(),
  newElo: integer("new_elo").notNull(),
  eloDelta: integer("elo_delta").notNull(),
  createdAt: timestamp("created_at").notNull().defaultNow(),
}, (table) => {
  return {
    // verifyMatch() inserts exactly one row per (matchId, athleteId) —
    // never more, since a match has exactly two participants and is only
    // meant to be verified once. This is the database-level backstop: even
    // if two concurrent verification requests both pass the application's
    // status check before either commits, the second transaction's ELO
    // ledger insert hits this constraint and the whole transaction rolls
    // back — real ELO can't be double-applied. `arm` is not part of the key
    // because a single match has exactly one arm value; including it would
    // be redundant, not more correct.
    matchAthleteUnique: uniqueIndex("idx_elo_ledger_match_athlete").on(table.matchId, table.athleteId),
  };
});

export const brackets = pgTable("brackets", {
  id: uuid("id").primaryKey().defaultRandom(),
  eventId: uuid("event_id").references(() => events.id).notNull(),
  name: varchar("name", { length: 255 }).notNull(),
  format: varchar("format", { length: 50 }).notNull(),
  division: varchar("division", { length: 50 }).notNull(),
  weightClass: varchar("weight_class", { length: 50 }).notNull(),
  arm: varchar("arm", { length: 10 }).notNull(),
  status: varchar("status", { length: 50 }).notNull().default("DRAFT"),
  seedingLocked: boolean("seeding_locked").notNull().default(false),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
}, (table) => ({
  eventIdIdx: index("idx_brackets_event_id").on(table.eventId),
}));

export const bracketSeeds = pgTable("bracket_seeds", {
  id: uuid("id").primaryKey().defaultRandom(),
  bracketId: uuid("bracket_id").references(() => brackets.id).notNull(),
  athleteId: uuid("athlete_id").references(() => athleteProfiles.id).notNull(),
  seedPosition: integer("seed_position").notNull(),
  isManualOverride: boolean("is_manual_override").notNull().default(false),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const matchTables = pgTable("match_tables", {
  id: uuid("id").primaryKey().defaultRandom(),
  eventId: uuid("event_id").references(() => events.id, { onDelete: "cascade" }).notNull(),
  name: varchar("name", { length: 100 }).notNull(),
  status: varchar("status", { length: 50 }).notNull().default("IDLE"),
  currentMatchId: uuid("current_match_id"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
}, (table) => {
  return {
    eventIdIdx: index("idx_match_tables_event_id").on(table.eventId),
  };
});

export const tournamentMatches = pgTable("tournament_matches", {
  id: uuid("id").primaryKey().defaultRandom(),
  bracketId: uuid("bracket_id").references(() => brackets.id).notNull(),
  round: integer("round").notNull(),
  matchIndex: integer("match_index").notNull(),
  bracketType: varchar("bracket_type", { length: 50 }).notNull().default("PRIMARY"),
  athleteAId: uuid("athlete_a_id").references(() => athleteProfiles.id),
  athleteBId: uuid("athlete_b_id").references(() => athleteProfiles.id),
  winnerId: uuid("winner_id").references(() => athleteProfiles.id),
  scoreLine: varchar("score_line", { length: 50 }),
  status: varchar("status", { length: 50 }).notNull().default("PENDING"),
  tableId: uuid("table_id").references(() => matchTables.id),
  refereeId: uuid("referee_id").references(() => users.id),
  nextMatchId: uuid("next_match_id"),
  nextMatchPlayerPosition: varchar("next_match_player_position", { length: 1 }),
  losersNextMatchId: uuid("losers_next_match_id"),
  province: varchar("province", { length: 100 }),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
}, (table) => {
  return {
    provinceIdx: index("idx_tournament_matches_province").on(table.province),
    bracketIdIdx: index("idx_tournament_matches_bracket_id").on(table.bracketId),
    athleteAIdIdx: index("idx_tournament_matches_athlete_a_id").on(table.athleteAId),
    athleteBIdIdx: index("idx_tournament_matches_athlete_b_id").on(table.athleteBId),
    refereeIdIdx: index("idx_tournament_matches_referee_id").on(table.refereeId),
    statusIdx: index("idx_tournament_matches_status").on(table.status),
  };
});

export const tournamentTableQueue = pgTable("tournament_table_queue", {
  id: uuid("id").primaryKey().defaultRandom(),
  tableId: uuid("table_id").references(() => matchTables.id, { onDelete: "cascade" }).notNull(),
  matchId: uuid("match_id").references(() => tournamentMatches.id, { onDelete: "cascade" }).notNull(),
  position: integer("position").notNull(),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
}, (table) => {
  return {
    matchUnique: uniqueIndex("idx_tournament_table_queue_match_id").on(table.matchId),
    tablePositionUnique: uniqueIndex("idx_tournament_table_queue_table_position").on(table.tableId, table.position),
    tableIdIdx: index("idx_tournament_table_queue_table_id").on(table.tableId),
  };
});

export const officialWeighins = pgTable("official_weighins", {
  id: uuid("id").primaryKey().defaultRandom(),
  registrationId: uuid("registration_id").references(() => eventRegistrations.id).notNull(),
  attemptNumber: integer("attempt_number").notNull(),
  weight: real("weight").notNull(),
  unit: varchar("unit", { length: 10 }).notNull().default("kg"),
  status: varchar("status", { length: 50 }).notNull(),
  certifiedBy: uuid("certified_by").references(() => users.id).notNull(),
  isLocked: boolean("is_locked").notNull().default(false),
  reassignedDivision: varchar("reassigned_division", { length: 50 }),
  reassignedWeightClass: varchar("reassigned_weight_class", { length: 50 }),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const pendingActions = pgTable("pending_actions", {
  id: uuid("id").primaryKey().defaultRandom(),
  userId: uuid("user_id").references(() => users.id).notNull(),
  idempotencyKey: varchar("idempotency_key", { length: 255 }).notNull().unique(),
  actionType: varchar("action_type", { length: 100 }).notNull(),
  payload: jsonb("payload").notNull(),
  status: varchar("status", { length: 50 }).notNull().default("PENDING"),
  errorReason: text("error_reason"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const syncTombstones = pgTable("sync_tombstones", {
  id: uuid("id").primaryKey().defaultRandom(),
  tableName: varchar("table_name", { length: 100 }).notNull(),
  recordId: uuid("record_id").notNull(),
  ownerUserId: uuid("owner_user_id").references(() => users.id),
  deletedAt: timestamp("deleted_at").notNull().defaultNow(),
});

export const scheduledJobs = pgTable("scheduled_jobs", {
  id: uuid("id").primaryKey().defaultRandom(),
  jobType: text("job_type").notNull(),
  payload: jsonb("payload"),
  status: text("status").notNull().default("pending"),
  scheduledFor: timestamp("scheduled_for").notNull(),
  lastRunAt: timestamp("last_run_at"),
  lastError: text("last_error"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const informalEvents = pgTable("informal_events", {
  id: uuid("id").primaryKey().defaultRandom(),
  createdByUserId: uuid("created_by_user_id").references(() => users.id).notNull(),
  title: varchar("title", { length: 255 }).notNull(),
  description: text("description").notNull(),
  city: varchar("city", { length: 100 }).notNull(),
  province: varchar("province", { length: 100 }),
  scheduledAt: timestamp("scheduled_at").notNull(),
  maxParticipants: integer("max_participants"),
  isPublic: boolean("is_public").notNull().default(true),
  latitude: real("latitude"),
  longitude: real("longitude"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const informalEventParticipants = pgTable("informal_event_participants", {
  id: uuid("id").primaryKey().defaultRandom(),
  informalEventId: uuid("informal_event_id").references(() => informalEvents.id).notNull(),
  userId: uuid("user_id").references(() => users.id).notNull(),
  joinedAt: timestamp("joined_at").notNull().defaultNow(),
});

export const userDevices = pgTable("user_devices", {
  id: uuid("id").primaryKey().defaultRandom(),
  userId: uuid("user_id").references(() => users.id).notNull(),
  deviceId: varchar("device_id", { length: 255 }).notNull().unique(),
  platform: varchar("platform", { length: 50 }).notNull(),
  fcmToken: varchar("fcm_token", { length: 512 }),
  apnsToken: varchar("apns_token", { length: 512 }),
  appVersion: varchar("app_version", { length: 50 }),
  locale: varchar("locale", { length: 50 }),
  timezone: varchar("timezone", { length: 100 }),
  pushEnabled: boolean("push_enabled").notNull().default(true),
  lastActiveAt: timestamp("last_active_at").notNull().defaultNow(),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const userDeviceTokens = pgTable("user_device_tokens", {
  id: uuid("id").primaryKey().defaultRandom(),
  userId: uuid("user_id").references(() => users.id).notNull(),
  token: varchar("token", { length: 255 }).notNull(),
  deviceType: varchar("device_type", { length: 50 }).notNull(),
  lastUsedAt: timestamp("last_used_at").notNull().defaultNow(),
  createdAt: timestamp("created_at").notNull().defaultNow(),
});

export const notifications = pgTable("notifications", {
  id: uuid("id").primaryKey().defaultRandom(),
  userId: uuid("user_id").references(() => users.id).notNull(),
  title: varchar("title", { length: 255 }).notNull(),
  content: text("content").notNull(),
  priority: varchar("priority", { length: 20 }).notNull().default("LOW"),
  category: varchar("category", { length: 50 }).notNull(),
  status: varchar("status", { length: 20 }).notNull().default("UNREAD"),
  groupId: varchar("group_id", { length: 100 }),
  expiresAt: timestamp("expires_at"),
  metadata: jsonb("metadata"),
  deliveryReceipts: jsonb("delivery_receipts"),
  retryCount: integer("retry_count").notNull().default(0),
  maxRetries: integer("max_retries").notNull().default(3),
  lastAttemptAt: timestamp("last_attempt_at"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
}, (table) => ({
  userIdIdx: index("idx_notifications_user_id").on(table.userId),
  userStatusIdx: index("idx_notifications_user_status").on(table.userId, table.status),
  createdAtIdx: index("idx_notifications_created_at").on(table.createdAt),
}));

export const refereeCertifications = pgTable("referee_certifications", {
  id: uuid("id").primaryKey().defaultRandom(),
  userId: uuid("user_id").references(() => users.id).notNull(),
  athleteId: uuid("athlete_id"),
  issuerType: varchar("issuer_type", { length: 24 }).notNull().default("ARMSPHERE"),
  issuingOrganizationId: uuid("issuing_organization_id").references(() => organizations.id, { onDelete: "set null" }),
  issuingTeamId: uuid("issuing_team_id").references(() => teams.id, { onDelete: "set null" }),
  issuedByUserId: uuid("issued_by_user_id").references(() => users.id, { onDelete: "set null" }),
  certificationLevel: varchar("certification_level", { length: 100 }).notNull(),
  legacyTierLabel: varchar("legacy_tier_label", { length: 100 }),
  issuedAt: timestamp("issued_at").notNull(),
  expiresAt: timestamp("expires_at"),
  issuingBody: varchar("issuing_body", { length: 255 }).notNull(),
  status: varchar("status", { length: 50 }).notNull().default("ACTIVE"),
  notes: text("notes"),
  overrideNote: text("override_note"),
  overrideByUserId: uuid("override_by_user_id").references(() => users.id, { onDelete: "set null" }),
  revokedReason: text("revoked_reason"),
  revokedAt: timestamp("revoked_at"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
}, (table) => ({
  userIdIdx: index("idx_referee_certifications_user_id").on(table.userId),
  statusIdx: index("idx_referee_certifications_status").on(table.status),
  orgIdIdx: index("idx_referee_certifications_org_id").on(table.issuingOrganizationId),
  teamIdIdx: index("idx_referee_certifications_team_id").on(table.issuingTeamId),
  issuerTypeStatusIdx: index("idx_referee_certifications_issuer_type_status").on(table.issuerType, table.status),
  athleteIdIdx: index("idx_referee_certifications_athlete_id").on(table.athleteId),
}));

export const officialCertificates = pgTable("official_certificates", {
  id: uuid("id").primaryKey().defaultRandom(),
  certificateType: varchar("certificate_type", { length: 50 }).notNull(),
  status: varchar("status", { length: 50 }).notNull().default("BLOCKED"),
  eventId: uuid("event_id").references(() => events.id),
  recipientUserId: uuid("recipient_user_id").references(() => users.id),
  issuerUserId: uuid("issuer_user_id").references(() => users.id).notNull(),
  certificateNumber: varchar("certificate_number", { length: 100 }),
  fileKey: varchar("file_key", { length: 1024 }),
  sha256Hash: varchar("sha256_hash", { length: 64 }),
  metadata: jsonb("metadata"),
  blockedReason: text("blocked_reason"),
  idempotencyKey: varchar("idempotency_key", { length: 255 }).notNull().unique(),
  issuedAt: timestamp("issued_at"),
  expiresAt: timestamp("expires_at"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});


export const talentNominations = pgTable("talent_nominations", {
  id: uuid("id").primaryKey().defaultRandom(),
  nominatedByUserId: uuid("nominated_by_user_id").references(() => users.id).notNull(),
  nomineeName: varchar("nominee_name", { length: 255 }).notNull(),
  nomineeContact: varchar("nominee_contact", { length: 255 }),
  city: varchar("city", { length: 100 }).notNull(),
  province: varchar("province", { length: 100 }).notNull(),
  notes: text("notes"),
  status: varchar("status", { length: 50 }).notNull().default("PENDING"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
});

export const teamMembers = pgTable("team_members", {
  id: uuid("id").primaryKey().defaultRandom(),
  teamId: uuid("team_id").references(() => teams.id).notNull(),
  athleteId: uuid("athlete_id").references(() => athleteProfiles.id).notNull(),
  role: varchar("role", { length: 50 }).notNull().default("MEMBER"),
  joinedAt: timestamp("joined_at").notNull().defaultNow(),
}, (table) => {
  return {
    // The real database has enforced this since migration 0000
    // (idx_team_members_team_athlete) — the Drizzle schema just never
    // declared it, so drizzle-kit had no way to know about it. Declaring it
    // now reconciles the two; drizzle-kit generate below should therefore
    // detect NO diff for this table (it already exists in the DB).
    teamAthleteUnique: uniqueIndex("idx_team_members_team_athlete").on(table.teamId, table.athleteId),
  };
});

export const teams = pgTable("teams", {
  id: uuid("id").primaryKey().defaultRandom(),
  name: varchar("name", { length: 255 }).notNull(),
  description: text("description"),
  city: varchar("city", { length: 120 }),
  region: varchar("region", { length: 120 }),
  foundedAt: timestamp("founded_at"),
  clubId: uuid("club_id").references(() => athleteClubs.id),
  wins: integer("wins").notNull().default(0),
  losses: integer("losses").notNull().default(0),
  draws: integer("draws").notNull().default(0),
  clubWarWins: integer("club_war_wins").notNull().default(0),
  clubWarLosses: integer("club_war_losses").notNull().default(0),
  clubWarDraws: integer("club_war_draws").notNull().default(0),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const communityPosts = pgTable("community_posts", {
  id: uuid("id").primaryKey().defaultRandom(),
  athleteId: uuid("athlete_id").references(() => athleteProfiles.id).notNull(),
  externalUrl: varchar("external_url", { length: 1024 }).notNull(),
  platform: varchar("platform", { length: 50 }).notNull(),
  category: varchar("category", { length: 50 }),
  exerciseType: varchar("exercise_type", { length: 50 }),
  weightKg: numeric("weight_kg", { precision: 10, scale: 2 }),
  reps: integer("reps"),
  caption: text("caption"),
  matchId: uuid("match_id").references(() => matches.id),
  moderationStatus: varchar("moderation_status", { length: 50 }).notNull().default("PENDING"),
  moderatedBy: uuid("moderated_by").references(() => users.id),
  moderatedAt: timestamp("moderated_at"),
  isDeleted: boolean("is_deleted").notNull().default(false),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const postComments = pgTable("post_comments", {
  id: uuid("id").primaryKey().defaultRandom(),
  postId: uuid("post_id").references(() => communityPosts.id).notNull(),
  athleteId: uuid("athlete_id").references(() => athleteProfiles.id).notNull(),
  body: text("body").notNull(),
  isDeleted: boolean("is_deleted").notNull().default(false),
  createdAt: timestamp("created_at").notNull().defaultNow(),
});

export const postLikes = pgTable("post_likes", {
  id: uuid("id").primaryKey().defaultRandom(),
  postId: uuid("post_id").references(() => communityPosts.id).notNull(),
  athleteId: uuid("athlete_id").references(() => athleteProfiles.id).notNull(),
  createdAt: timestamp("created_at").notNull().defaultNow(),
});

export const championshipTitles = pgTable("championship_titles", {
  id: uuid("id").primaryKey().defaultRandom(),
  name: varchar("name", { length: 255 }).notNull(),
  arm: varchar("arm", { length: 5 }).notNull(),
  division: varchar("division", { length: 50 }).notNull(),
  weightClass: varchar("weight_class", { length: 50 }).notNull(),
  activeChampionId: uuid("active_champion_id").references(() => athleteProfiles.id),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const beltLineage = pgTable("belt_lineage", {
  id: uuid("id").primaryKey().defaultRandom(),
  titleId: uuid("title_id").references(() => championshipTitles.id).notNull(),
  athleteId: uuid("athlete_id").references(() => athleteProfiles.id).notNull(),
  acquiredAt: timestamp("acquired_at").notNull(),
  vacatedAt: timestamp("vacated_at"),
  reason: varchar("reason", { length: 255 }).notNull(),
  defensesCount: integer("defenses_count").notNull().default(0),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const championshipChallenges = pgTable("championship_challenges", {
  id: uuid("id").primaryKey().defaultRandom(),
  titleId: uuid("title_id").references(() => championshipTitles.id).notNull(),
  challengerId: uuid("challenger_id").references(() => athleteProfiles.id).notNull(),
  status: varchar("status", { length: 50 }).notNull().default("PENDING"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const prestigeMetrics = pgTable("prestige_metrics", {
  id: uuid("id").primaryKey().defaultRandom(),
  athleteId: uuid("athlete_id").references(() => athleteProfiles.id).notNull().unique(),
  prestigeScore: real("prestige_score").notNull().default(0),
  pfpRank: integer("pfp_rank").notNull().default(0),
  dominanceMetric: real("dominance_metric").notNull().default(0),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const conversations = pgTable("conversations", {
  id: uuid("id").primaryKey().defaultRandom(),
  type: varchar("type", { length: 50 }).notNull().default("DIRECT"),
  metadata: jsonb("metadata"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const conversationParticipants = pgTable("conversation_participants", {
  id: uuid("id").primaryKey().defaultRandom(),
  conversationId: uuid("conversation_id").references(() => conversations.id).notNull(),
  userId: uuid("user_id").references(() => users.id).notNull(),
  joinedAt: timestamp("joined_at").notNull().defaultNow(),
  lastReadAt: timestamp("last_read_at"),
}, (table) => ({
  userIdIdx: index("idx_conversation_participants_user_id").on(table.userId),
  conversationIdIdx: index("idx_conversation_participants_conv_id").on(table.conversationId),
  convUserUnique: uniqueIndex("idx_conversation_participants_conv_user").on(table.conversationId, table.userId),
}));

export const messages = pgTable("messages", {
  id: uuid("id").primaryKey().defaultRandom(),
  conversationId: uuid("conversation_id").references(() => conversations.id).notNull(),
  senderId: uuid("sender_id").references(() => users.id).notNull(),
  content: text("content").notNull(),
  attachments: jsonb("attachments"),
  isEdited: boolean("is_edited").notNull().default(false),
  isDeleted: boolean("is_deleted").notNull().default(false),
  sequence: integer("sequence").notNull().default(1),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
}, (table) => ({
  convCreatedIdx: index("idx_messages_conv_created_at").on(table.conversationId, table.createdAt),
  senderIdIdx: index("idx_messages_sender_id").on(table.senderId),
}));

export const userCommunicationPreferences = pgTable("user_communication_preferences", {
  id: uuid("id").primaryKey().defaultRandom(),
  userId: uuid("user_id").references(() => users.id).notNull().unique(),
  pushEnabled: boolean("push_enabled").notNull().default(true),
  emailEnabled: boolean("email_enabled").notNull().default(true),
  smsEnabled: boolean("sms_enabled").notNull().default(true),
  quietHoursEnabled: boolean("quiet_hours_enabled").notNull().default(false),
  quietHoursStart: varchar("quiet_hours_start", { length: 5 }),
  quietHoursEnd: varchar("quiet_hours_end", { length: 5 }),
  quietHoursTimezone: varchar("quiet_hours_timezone", { length: 50 }),
  categoriesConfig: jsonb("categories_config"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const follows = pgTable("follows", {
  id: uuid("id").primaryKey().defaultRandom(),
  followerId: uuid("follower_id").references(() => athleteProfiles.id).notNull(),
  followingId: uuid("following_id").references(() => athleteProfiles.id).notNull(),
  createdAt: timestamp("created_at").notNull().defaultNow(),
});

export const userRoleGrants = pgTable("user_role_grants", {
  id: uuid("id").primaryKey().defaultRandom(),
  userId: uuid("user_id").references(() => users.id).notNull(),
  role: varchar("role", { length: 50 }).notNull(),
  status: varchar("status", { length: 50 }).notNull().default("ACTIVE"),
  scope: varchar("scope", { length: 100 }),
  grantedBy: uuid("granted_by").references(() => users.id),
  grantedAt: timestamp("granted_at").notNull().defaultNow(),
  revokedAt: timestamp("revoked_at"),
  revocationReason: text("revocation_reason"),
  verificationMetadata: jsonb("verification_metadata"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
}, (table) => {
  return {
    userRoleIdx: uniqueIndex("idx_user_role_grants_user_role").on(table.userId, table.role),
    userStatusIdx: index("idx_user_role_grants_user_status").on(table.userId, table.status),
  };
});

export const roleApplications = pgTable("role_applications", {
  id: uuid("id").primaryKey().defaultRandom(),
  userId: uuid("user_id").references(() => users.id).notNull(),
  athleteId: uuid("athlete_id"),
  targetIssuerType: varchar("target_issuer_type", { length: 24 }).notNull().default("ORGANIZATION"),
  targetOrganizationId: uuid("target_organization_id").references(() => organizations.id, { onDelete: "set null" }),
  targetTeamId: uuid("target_team_id").references(() => teams.id, { onDelete: "set null" }),
  role: varchar("role", { length: 50 }).notNull(),
  status: varchar("status", { length: 50 }).notNull().default("PENDING"),
  experienceDetails: text("experience_details"),
  certificationNumber: varchar("certification_number", { length: 100 }),
  documents: jsonb("documents"),
  reviewerId: uuid("reviewer_id").references(() => users.id),
  reviewedAt: timestamp("reviewed_at"),
  reviewNotes: text("review_notes"),
  decidedByLabel: varchar("decided_by_label", { length: 255 }),
  adminOverrideBy: uuid("admin_override_by").references(() => users.id, { onDelete: "set null" }),
  adminOverrideReason: text("admin_override_reason"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
}, (table) => {
  return {
    userRoleStatusIdx: index("idx_role_applications_user_role_status").on(table.userId, table.role, table.status),
    statusIdx: index("idx_role_applications_status").on(table.status),
    targetOrgStatusIdx: index("idx_role_applications_target_org_status").on(table.targetOrganizationId, table.status),
    targetTeamStatusIdx: index("idx_role_applications_target_team_status").on(table.targetTeamId, table.status),
  };
});

export const supportTickets = pgTable("support_tickets", {
  id: uuid("id").primaryKey().defaultRandom(),
  userId: uuid("user_id").references(() => users.id).notNull(),
  assignedAgentId: uuid("assigned_agent_id").references(() => users.id),
  category: varchar("category", { length: 50 }).notNull().default("GENERAL"),
  priority: varchar("priority", { length: 20 }).notNull().default("NORMAL"),
  subject: varchar("subject", { length: 255 }).notNull(),
  description: text("description").notNull(),
  status: varchar("status", { length: 30 }).notNull().default("OPEN"),
  resolutionNotes: text("resolution_notes"),
  resolvedAt: timestamp("resolved_at"),
  resolvedById: uuid("resolved_by_id").references(() => users.id),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
}, (table) => {
  return {
    userIdx: index("idx_support_tickets_user").on(table.userId),
    agentIdx: index("idx_support_tickets_agent").on(table.assignedAgentId),
    statusIdx: index("idx_support_tickets_status").on(table.status),
    createdAtIdx: index("idx_support_tickets_created_at").on(table.createdAt),
  };
});

export const supportTicketMessages = pgTable("support_ticket_messages", {
  id: uuid("id").primaryKey().defaultRandom(),
  ticketId: uuid("ticket_id").references(() => supportTickets.id).notNull(),
  senderId: uuid("sender_id").references(() => users.id).notNull(),
  message: text("message").notNull(),
  isInternal: boolean("is_internal").notNull().default(false),
  createdAt: timestamp("created_at").notNull().defaultNow(),
}, (table) => {
  return {
    ticketIdx: index("idx_support_ticket_messages_ticket").on(table.ticketId),
    senderIdx: index("idx_support_ticket_messages_sender").on(table.senderId),
  };
});

export const sparringInvites = pgTable("sparring_invites", {
  id: uuid("id").primaryKey().defaultRandom(),
  senderTeamId: uuid("sender_team_id").references(() => teams.id).notNull(),
  recipientTeamId: uuid("recipient_team_id").references(() => teams.id).notNull(),
  creatorId: uuid("creator_id").references(() => users.id).notNull(),
  responderId: uuid("responder_id").references(() => users.id),
  status: varchar("status", { length: 50 }).notNull().default("PENDING"),
  scheduledDate: timestamp("scheduled_date"),
  location: varchar("location", { length: 255 }),
  message: text("message"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
  respondedAt: timestamp("responded_at"),
}, (table) => {
  return {
    senderTeamIdx: index("idx_sparring_invites_sender_team").on(table.senderTeamId),
    recipientTeamIdx: index("idx_sparring_invites_recipient_team").on(table.recipientTeamId),
    statusIdx: index("idx_sparring_invites_status").on(table.status),
  };
});

export const radarBeacons = pgTable("radar_beacons", {
  id: uuid("id").primaryKey().defaultRandom(),
  userId: uuid("user_id").references(() => users.id).notNull(),
  beaconType: varchar("beacon_type", { length: 30 }).notNull(),
  title: varchar("title", { length: 255 }).notNull(),
  latitude: real("latitude").notNull(),
  longitude: real("longitude").notNull(),
  weightClass: varchar("weight_class", { length: 50 }),
  armPreference: varchar("arm_preference", { length: 20 }),
  expiresAt: timestamp("expires_at").notNull(),
  createdAt: timestamp("created_at").notNull().defaultNow(),
}, (table) => {
  return {
    expiresAtIdx: index("idx_radar_beacons_expires_at").on(table.expiresAt),
    userIdIdx: index("idx_radar_beacons_user_id").on(table.userId),
  };
});

export const teamChallenges = pgTable("team_challenges", {
  id: uuid("id").primaryKey().defaultRandom(),
  challengerTeamId: uuid("challenger_team_id").references(() => teams.id, { onDelete: "cascade" }).notNull(),
  opponentTeamId: uuid("opponent_team_id").references(() => teams.id, { onDelete: "cascade" }).notNull(),
  mode: varchar("mode", { length: 30 }).notNull().default("FRIENDLY"),
  status: varchar("status", { length: 40 }).notNull().default("PENDING_MIRROR"),
  createdByUserId: uuid("created_by_user_id").references(() => users.id, { onDelete: "cascade" }).notNull(),
  refereeUserId: uuid("referee_user_id").references(() => users.id, { onDelete: "set null" }),
  refereeStatus: varchar("referee_status", { length: 30 }).notNull().default("NONE"),
  proposedScheduledAt: timestamp("proposed_scheduled_at"),
  proposedVenue: varchar("proposed_venue", { length: 255 }),
  proposedCity: varchar("proposed_city", { length: 120 }),
  scheduleProposedByTeamId: uuid("schedule_proposed_by_team_id").references(() => teams.id, { onDelete: "set null" }),
  scheduleConfirmedByChallenger: boolean("schedule_confirmed_by_challenger").notNull().default(false),
  scheduleConfirmedByOpponent: boolean("schedule_confirmed_by_opponent").notNull().default(false),
  counterProposedByTeamId: uuid("counter_proposed_by_team_id").references(() => teams.id, { onDelete: "set null" }),
  scorecardSubmittedByTeamId: uuid("scorecard_submitted_by_team_id").references(() => teams.id, { onDelete: "set null" }),
  challengerScore: integer("challenger_score").notNull().default(0),
  opponentScore: integer("opponent_score").notNull().default(0),
  winnerTeamId: uuid("winner_team_id").references(() => teams.id, { onDelete: "set null" }),
  notes: text("notes"),
  completedAt: timestamp("completed_at"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
}, (table) => {
  return {
    challengerTeamIdx: index("idx_team_challenges_challenger_team").on(table.challengerTeamId, table.status),
    opponentTeamIdx: index("idx_team_challenges_opponent_team").on(table.opponentTeamId, table.status),
    refereeIdx: index("idx_team_challenges_referee").on(table.refereeUserId, table.refereeStatus),
  };
});

export const teamChallengeBouts = pgTable("team_challenge_bouts", {
  id: uuid("id").primaryKey().defaultRandom(),
  challengeId: uuid("challenge_id").references(() => teamChallenges.id, { onDelete: "cascade" }).notNull(),
  boutOrder: integer("bout_order").notNull().default(1),
  arm: varchar("arm", { length: 10 }).notNull(),
  weightCategory: varchar("weight_category", { length: 60 }).notNull().default("Open"),
  challengerAthleteId: uuid("challenger_athlete_id").references(() => athleteProfiles.id, { onDelete: "cascade" }).notNull(),
  opponentAthleteId: uuid("opponent_athlete_id").references(() => athleteProfiles.id, { onDelete: "set null" }),
  challengerReadiness: varchar("challenger_readiness", { length: 20 }).notNull().default("PENDING"),
  opponentReadiness: varchar("opponent_readiness", { length: 20 }).notNull().default("PENDING"),
  status: varchar("status", { length: 30 }).notNull().default("NOMINATED"),
  challengerQrVerified: boolean("challenger_qr_verified").notNull().default(false),
  opponentQrVerified: boolean("opponent_qr_verified").notNull().default(false),
  winnerSide: varchar("winner_side", { length: 20 }),
  winnerAthleteId: uuid("winner_athlete_id").references(() => athleteProfiles.id, { onDelete: "set null" }),
  scoreChallenger: integer("score_challenger"),
  scoreOpponent: integer("score_opponent"),
  matchId: uuid("match_id").references(() => matches.id, { onDelete: "set null" }),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
}, (table) => {
  return {
    challengeBoutOrderIdx: index("idx_team_challenge_bouts_challenge").on(table.challengeId, table.boutOrder),
  };
});

// --- Launch Hub: Waitlist & Cosmetic Theme Entitlements ---

export const launchCampaigns = pgTable("launch_campaigns", {
  id: uuid("id").primaryKey().defaultRandom(),
  slug: varchar("slug", { length: 64 }).notNull().unique(),
  launchAtUtc: timestamp("launch_at_utc", { withTimezone: true }),
  founderCap: integer("founder_cap").notNull().default(50),
  launchWindowDays: integer("launch_window_days").notNull().default(30),
  enabled: boolean("enabled").notNull().default(false),
  nextPosition: integer("next_position").notNull().default(1),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
});

export const waitlistEntries = pgTable("waitlist_entries", {
  id: uuid("id").primaryKey().defaultRandom(),
  campaignId: uuid("campaign_id").references(() => launchCampaigns.id).notNull(),
  email: varchar("email", { length: 320 }).notNull().unique(),
  displayName: varchar("display_name", { length: 120 }),
  roleInterest: varchar("role_interest", { length: 50 }),
  status: varchar("status", { length: 32 }).notNull().default("pending_verification"),
  verificationTokenHash: varchar("verification_token_hash", { length: 64 }),
  verificationSentAt: timestamp("verification_sent_at"),
  verificationExpiresAt: timestamp("verification_expires_at"),
  verifiedAt: timestamp("verified_at"),
  claimTokenHash: varchar("claim_token_hash", { length: 64 }),
  claimTokenSentAt: timestamp("claim_token_sent_at"),
  claimTokenExpiresAt: timestamp("claim_token_expires_at"),
  consentMarketing: boolean("consent_marketing").notNull().default(false),
  publicDisplayOptIn: boolean("public_display_opt_in").notNull().default(false),
  rejectedReason: text("rejected_reason"),
  createdAt: timestamp("created_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
}, (table) => ({
  campaignIdx: index("idx_waitlist_entries_campaign_id").on(table.campaignId),
  statusIdx: index("idx_waitlist_entries_status").on(table.status),
  createdAtIdx: index("idx_waitlist_entries_created_at").on(table.createdAt),
  verificationTokenHashIdx: uniqueIndex("idx_waitlist_entries_verification_token_hash")
    .on(table.verificationTokenHash)
    .where(sql`${table.verificationTokenHash} IS NOT NULL`),
  claimTokenHashIdx: uniqueIndex("idx_waitlist_entries_claim_token_hash")
    .on(table.claimTokenHash)
    .where(sql`${table.claimTokenHash} IS NOT NULL`),
}));

export const waitlistPositions = pgTable("waitlist_positions", {
  id: uuid("id").primaryKey().defaultRandom(),
  entryId: uuid("entry_id").references(() => waitlistEntries.id, { onDelete: "cascade" }).notNull().unique(),
  campaignId: uuid("campaign_id").references(() => launchCampaigns.id).notNull(),
  position: integer("position").notNull(),
  founder: boolean("founder").notNull().default(false),
  founderNumber: integer("founder_number"),
  assignedAt: timestamp("assigned_at").notNull().defaultNow(),
}, (table) => ({
  campaignPositionUniqueIdx: uniqueIndex("idx_waitlist_positions_campaign_position").on(table.campaignId, table.position),
  campaignFounderNumberUniqueIdx: uniqueIndex("idx_waitlist_positions_campaign_founder_number")
    .on(table.campaignId, table.founderNumber)
    .where(sql`${table.founderNumber} IS NOT NULL`),
  founderIdx: index("idx_waitlist_positions_founder").on(table.founder),
}));

export const waitlistClaims = pgTable("waitlist_claims", {
  id: uuid("id").primaryKey().defaultRandom(),
  entryId: uuid("entry_id").references(() => waitlistEntries.id, { onDelete: "cascade" }).notNull().unique(),
  userId: uuid("user_id").references(() => users.id).notNull().unique(),
  claimTokenHash: varchar("claim_token_hash", { length: 64 }),
  claimedAt: timestamp("claimed_at").notNull().defaultNow(),
}, (table) => ({
  claimTokenHashUniqueIdx: uniqueIndex("idx_waitlist_claims_claim_token_hash")
    .on(table.claimTokenHash)
    .where(sql`${table.claimTokenHash} IS NOT NULL`),
}));

export const launchInterestSubmissions = pgTable("launch_interest_submissions", {
  id: uuid("id").primaryKey().defaultRandom(),
  email: varchar("email", { length: 320 }).notNull().unique(),
  createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow(),
}, (table) => ({
  createdAtIdx: index("idx_launch_interest_submissions_created_at").on(table.createdAt),
}));

export const themeEntitlements = pgTable("theme_entitlements", {
  id: uuid("id").primaryKey().defaultRandom(),
  userId: uuid("user_id").references(() => users.id).notNull(),
  themeId: varchar("theme_id", { length: 50 }).notNull(),
  source: varchar("source", { length: 32 }).notNull(),
  founderNumber: integer("founder_number"),
  waitlistEntryId: uuid("waitlist_entry_id").references(() => waitlistEntries.id, { onDelete: "set null" }),
  grantedByUserId: uuid("granted_by_user_id").references(() => users.id),
  reason: text("reason"),
  revokedAt: timestamp("revoked_at"),
  grantedAt: timestamp("granted_at").notNull().defaultNow(),
  updatedAt: timestamp("updated_at").notNull().defaultNow(),
}, (table) => ({
  userThemeUniqueIdx: uniqueIndex("idx_theme_entitlements_user_theme").on(table.userId, table.themeId),
  founderNumberUniqueIdx: uniqueIndex("idx_theme_entitlements_founder_number")
    .on(table.founderNumber)
    .where(sql`${table.founderNumber} IS NOT NULL`),
  sourceIdx: index("idx_theme_entitlements_source").on(table.source),
}));



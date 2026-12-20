-- ORG-CERT-03: Backward-compatible issuer-based referee certifications & application routing.
-- Additive only: preserves 100% of existing certification history, audit ledger records, and SHA-256 chains.

ALTER TABLE "referee_certifications"
  ADD COLUMN IF NOT EXISTS "issuer_type" varchar(24) NOT NULL DEFAULT 'ARMSPHERE',
  ADD COLUMN IF NOT EXISTS "issuing_team_id" uuid REFERENCES "teams"("id") ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS "legacy_tier_label" varchar(100),
  ADD COLUMN IF NOT EXISTS "override_note" text,
  ADD COLUMN IF NOT EXISTS "override_by_user_id" uuid REFERENCES "users"("id") ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS "revoked_reason" text,
  ADD COLUMN IF NOT EXISTS "revoked_at" timestamp;

-- Preserve original tier label and map existing rows to their exact real issuer type.
UPDATE "referee_certifications"
SET "legacy_tier_label" = COALESCE("legacy_tier_label", "certification_level"),
    "issuer_type" = CASE
      WHEN "issuing_organization_id" IS NOT NULL THEN 'ORGANIZATION'
      WHEN "issuing_team_id" IS NOT NULL THEN 'TEAM'
      ELSE 'ARMSPHERE'
    END;

-- Reconcile any legacy rows whose issuing_body matches a registered organization by name.
UPDATE "referee_certifications" rc
SET "issuing_organization_id" = o."id",
    "issuer_type" = 'ORGANIZATION'
FROM "organizations" o
WHERE rc."issuing_organization_id" IS NULL
  AND rc."issuing_team_id" IS NULL
  AND lower(trim(rc."issuing_body")) = lower(trim(o."name"));

CREATE INDEX IF NOT EXISTS "idx_referee_certifications_team_id"
  ON "referee_certifications" ("issuing_team_id");

CREATE INDEX IF NOT EXISTS "idx_referee_certifications_issuer_type_status"
  ON "referee_certifications" ("issuer_type", "status");

ALTER TABLE "role_applications"
  ADD COLUMN IF NOT EXISTS "target_issuer_type" varchar(24) NOT NULL DEFAULT 'ORGANIZATION',
  ADD COLUMN IF NOT EXISTS "target_team_id" uuid REFERENCES "teams"("id") ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS "decided_by_label" varchar(255),
  ADD COLUMN IF NOT EXISTS "admin_override_by" uuid REFERENCES "users"("id") ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS "admin_override_reason" text;

UPDATE "role_applications"
SET "target_issuer_type" = CASE
  WHEN "target_organization_id" IS NOT NULL THEN 'ORGANIZATION'
  WHEN "target_team_id" IS NOT NULL THEN 'TEAM'
  ELSE 'ARMSPHERE'
END;

CREATE INDEX IF NOT EXISTS "idx_role_applications_target_team_status"
  ON "role_applications" ("target_team_id", "status");

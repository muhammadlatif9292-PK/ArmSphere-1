CREATE TABLE IF NOT EXISTS "tournament_payment_submissions" (
  "id" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  "registration_id" uuid NOT NULL REFERENCES "event_registrations"("id"),
  "tournament_id" uuid NOT NULL REFERENCES "events"("id"),
  "athlete_id" uuid NOT NULL REFERENCES "athlete_profiles"("id"),
  "organization_id" uuid REFERENCES "organizations"("id"),
  "method" varchar(32) NOT NULL,
  "amount_pkr" integer NOT NULL CHECK ("amount_pkr" > 0),
  "transaction_reference" varchar(128),
  "receipt_bucket" varchar(255),
  "receipt_image_key" text,
  "status" varchar(32) NOT NULL DEFAULT 'PENDING_VERIFICATION',
  "reviewed_by_user_id" uuid REFERENCES "users"("id"),
  "review_notes" text,
  "reviewed_at" timestamp,
  "created_at" timestamp NOT NULL DEFAULT now(),
  "updated_at" timestamp NOT NULL DEFAULT now(),
  CONSTRAINT "chk_tournament_payment_method"
    CHECK ("method" IN ('RAAST', 'EASYPAISA', 'JAZZCASH', 'BANK_IBFT', 'CASH_AT_VENUE')),
  CONSTRAINT "chk_tournament_payment_status"
    CHECK ("status" IN ('UNPAID', 'PENDING_VERIFICATION', 'VERIFIED', 'REJECTED', 'CASH_DUE_AT_VENUE')),
  CONSTRAINT "chk_tournament_payment_receipt"
    CHECK (
      "status" = 'UNPAID'
      OR
      ("method" = 'CASH_AT_VENUE' AND "receipt_image_key" IS NULL AND "transaction_reference" IS NULL)
      OR
      ("method" <> 'CASH_AT_VENUE' AND "receipt_image_key" IS NOT NULL AND "transaction_reference" IS NOT NULL)
    )
);

CREATE INDEX IF NOT EXISTS "idx_tournament_payment_submissions_registration"
  ON "tournament_payment_submissions" ("registration_id");
CREATE INDEX IF NOT EXISTS "idx_tournament_payment_submissions_tournament_status"
  ON "tournament_payment_submissions" ("tournament_id", "status");

CREATE UNIQUE INDEX IF NOT EXISTS "uq_tournament_payment_reference_active"
  ON "tournament_payment_submissions" ("organization_id", "method", "transaction_reference")
  WHERE "transaction_reference" IS NOT NULL
    AND "status" IN ('PENDING_VERIFICATION', 'VERIFIED');

-- ARM-POLISH-10X: Backward-compatible social links JSONB for organizations.
-- Additive and idempotent: safe on fresh databases and already-reconciled environments.

ALTER TABLE "organizations"
  ADD COLUMN IF NOT EXISTS "social_links" jsonb;

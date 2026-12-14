import { z } from "zod";

/**
 * Postgres-compatible UUID validation.
 *
 * Matches the Postgres `uuid` column type: any 8-4-4-4-12 hexadecimal form.
 * It intentionally does NOT enforce RFC 9562 version/variant nibbles, which
 * keeps behavior identical to zod v3 and accepts every UUID that Postgres
 * itself accepts.
 */
const PG_UUID_RE = /^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/;

export const uuidString = (params?: string | { message?: string }) =>
  z.string().regex(
    PG_UUID_RE,
    typeof params === "string"
      ? params
      : params?.message
        ? { error: params.message }
        : undefined
  );

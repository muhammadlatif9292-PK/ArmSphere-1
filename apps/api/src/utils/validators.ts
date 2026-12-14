import { z } from "zod";

/**
 * Matches canonical 36-character hexadecimal UUID strings (both RFC-4122 and
 * PostgreSQL-valid nil/deterministic UUIDs used in fixtures).
 */
export const UUID_REGEX =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function uuidString(
  messageOrOptions?: string | { message?: string }
): z.ZodString {
  const message =
    typeof messageOrOptions === "string"
      ? messageOrOptions
      : messageOrOptions?.message || "Invalid UUID format";

  return z.string().regex(UUID_REGEX, message);
}

export interface RootDbErrorShape {
  code?: string;
  constraint?: string;
  detail?: string;
  table?: string;
  column?: string;
  message?: string;
  [key: string]: unknown;
}

/**
 * Unwraps nested ORM/driver error wrappers (such as DrizzleQueryError -> pg DatabaseError)
 * to inspect the underlying PostgreSQL error code, constraint name, and message.
 */
export function rootDbError(err: unknown): RootDbErrorShape {
  if (!err || typeof err !== "object") {
    return { message: err != null ? String(err) : undefined };
  }

  let current: Record<string, unknown> = err as Record<string, unknown>;
  let deepest: Record<string, unknown> = current;
  const visited = new Set<unknown>();

  for (let depth = 0; depth < 8; depth++) {
    if (visited.has(current)) {
      break;
    }
    visited.add(current);
    deepest = current;

    if (typeof current.code === "string" && current.code.length > 0) {
      return current as RootDbErrorShape;
    }

    const next = current.cause ?? current.originalError;
    if (next && typeof next === "object") {
      current = next as Record<string, unknown>;
    } else {
      break;
    }
  }

  return deepest as RootDbErrorShape;
}

/**
 * Unwrap drizzle-orm >= 0.44 DrizzleQueryError wrappers down to the root
 * Postgres error so `code` (23505, 42703, ...) and the raw message become
 * readable again. Safe on already-raw errors: returns the input unchanged
 * when there is no cause chain.
 */
export function rootDbError<T = any>(err: unknown): T {
  let e: any = err;
  let guard = 0;
  while (e && e.cause && guard < 10) {
    e = e.cause;
    guard += 1;
  }
  return e as T;
}

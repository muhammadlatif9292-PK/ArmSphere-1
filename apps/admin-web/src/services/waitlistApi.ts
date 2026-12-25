export type InterestSubmitResult =
  | { kind: 'recorded'; message: string }
  | { kind: 'rate_limited'; message: string }
  | { kind: 'validation_error'; message: string }
  | { kind: 'error'; message: string };

export interface InterestSubmitPayload {
  email: string;
  /** Honeypot anti-spam field — always empty for real visitors. */
  website?: string;
}

const DEFAULT_RECORDED_MESSAGE =
  "You're on the ArmSphere interest list. We'll let you know when the app is ready.";

export interface InterestCountData {
  /** Rounded down to increments of `threshold` (e.g., 0 for 0..4, 5 for 5..9). */
  count: number;
  approximate: boolean;
  threshold: number;
}

interface ApiResponseBody {
  success?: boolean;
  code?: string;
  detail?: string;
  message?: string;
  data?: {
    status?: string;
    message?: string;
    count?: number;
    approximate?: boolean;
    threshold?: number;
  };
  errors?: Record<string, string>;
}

/**
 * Calls the simplified pre-launch interest endpoint (`POST /api/v1/launch-interest`).
 *
 * Security invariants:
 * - Fails closed: only HTTP 202 with `success: true` produces `recorded`.
 * - Preserves generic privacy-safe messaging (never distinguishes new vs duplicate emails).
 * - Requires no email verification, no account creation, and no Resend dependency.
 */
export async function submitInterestEmail(
  payload: InterestSubmitPayload
): Promise<InterestSubmitResult> {
  const email = payload.email.trim();
  const body = JSON.stringify({
    email,
    ...(payload.website ? { website: payload.website } : {}),
  });

  let response: Response;
  try {
    response = await fetch('/api/v1/launch-interest', {
      method: 'POST',
      credentials: 'same-origin',
      headers: {
        'Content-Type': 'application/json',
        Accept: 'application/json',
      },
      body,
    });
  } catch {
    return {
      kind: 'error',
      message: 'Unable to reach ArmSphere right now. Please check your connection and try again.',
    };
  }

  let parsed: ApiResponseBody | null = null;
  try {
    parsed = (await response.json()) as ApiResponseBody;
  } catch {
    parsed = null;
  }

  if (response.status === 202 && parsed?.success === true) {
    return {
      kind: 'recorded',
      message:
        typeof parsed.data?.message === 'string' && parsed.data.message.trim().length > 0
          ? parsed.data.message
          : DEFAULT_RECORDED_MESSAGE,
    };
  }

  if (response.status === 429) {
    return {
      kind: 'rate_limited',
      message: 'Too many requests. Please wait a minute before trying again.',
    };
  }

  if (response.status === 400) {
    const emailError = parsed?.errors?.email;
    return {
      kind: 'validation_error',
      message:
        (typeof emailError === 'string' && emailError.trim()) ||
        (typeof parsed?.detail === 'string' && parsed.detail.trim()) ||
        'Please enter a valid email address.',
    };
  }

  return {
    kind: 'error',
    message: 'Something went wrong while saving your interest. Please try again later.',
  };
}

/**
 * Fetches the public aggregate count of unique pre-launch interest submissions
 * (`GET /api/v1/launch-interest/count`).
 *
 * Returns `null` when unavailable or invalid so the Hub hides the counter gracefully
 * instead of fabricating or displaying stale numbers.
 */
export async function fetchInterestCount(): Promise<InterestCountData | null> {
  let response: Response;
  try {
    response = await fetch('/api/v1/launch-interest/count', {
      method: 'GET',
      credentials: 'same-origin',
      headers: {
        Accept: 'application/json',
      },
    });
  } catch {
    return null;
  }

  if (!response.ok) {
    return null;
  }

  try {
    const parsed = (await response.json()) as ApiResponseBody;
    const rawCount = parsed?.data?.count;
    const rawThreshold = parsed?.data?.threshold;
    if (
      parsed?.success === true &&
      typeof rawCount === 'number' &&
      Number.isInteger(rawCount) &&
      rawCount >= 0
    ) {
      const threshold =
        typeof rawThreshold === 'number' && Number.isInteger(rawThreshold) && rawThreshold >= 1
          ? rawThreshold
          : 5;
      return {
        count: rawCount,
        approximate: parsed.data?.approximate !== false,
        threshold,
      };
    }
    return null;
  } catch {
    return null;
  }
}

// Legacy export aliases kept only to avoid surprising external tooling during migration.
export type WaitlistSubmitResult = InterestSubmitResult;
export const submitWaitlistEmail = submitInterestEmail;

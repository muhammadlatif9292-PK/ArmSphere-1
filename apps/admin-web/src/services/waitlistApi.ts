export type WaitlistSubmitResult =
  | { kind: 'pending_verification'; message: string }
  | { kind: 'disabled'; message: string }
  | { kind: 'email_unavailable'; message: string }
  | { kind: 'rate_limited'; message: string }
  | { kind: 'validation_error'; message: string }
  | { kind: 'error'; message: string };

export interface WaitlistJoinPayload {
  email: string;
  consentMarketing?: boolean;
  publicDisplayOptIn?: boolean;
}

const DEFAULT_PENDING_MESSAGE =
  'If this email is eligible, a verification link has been sent. Please check your inbox.';

interface ApiResponseBody {
  success?: boolean;
  code?: string;
  detail?: string;
  message?: string;
  data?: {
    status?: string;
    message?: string;
  };
  errors?: Record<string, string>;
}

/**
 * Calls the existing Phase A same-origin waitlist endpoint (`POST /api/v1/waitlist`).
 *
 * Security invariants:
 * - Fails closed: only HTTP 202 with `success: true` produces `pending_verification`.
 * - Switches on machine-readable `code` because production error responses sanitize 5xx `detail`.
 * - Preserves backend anti-enumeration messaging (never distinguishes existing vs new emails).
 * - Never logs emails or tokens.
 */
export async function submitWaitlistEmail(
  payload: WaitlistJoinPayload
): Promise<WaitlistSubmitResult> {
  const email = payload.email.trim();
  const body = JSON.stringify({
    email,
    consentMarketing: Boolean(payload.consentMarketing),
    publicDisplayOptIn: Boolean(payload.publicDisplayOptIn),
  });

  let response: Response;
  try {
    response = await fetch('/api/v1/waitlist', {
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
      kind: 'pending_verification',
      message:
        typeof parsed.data?.message === 'string' && parsed.data.message.trim().length > 0
          ? parsed.data.message
          : DEFAULT_PENDING_MESSAGE,
    };
  }

  if (response.status === 503) {
    if (parsed?.code === 'WAITLIST_DISABLED') {
      return {
        kind: 'disabled',
        message: 'Waitlist registration is currently closed. Please check back soon.',
      };
    }
    if (
      parsed?.code === 'EMAIL_PROVIDER_UNCONFIGURED' ||
      parsed?.code === 'EMAIL_DELIVERY_FAILED'
    ) {
      return {
        kind: 'email_unavailable',
        message:
          'Verification email delivery is temporarily unavailable. No spot has been recorded — please try again later.',
      };
    }
    return {
      kind: 'error',
      message: 'Waitlist registration is temporarily unavailable. Please try again later.',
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
    message: 'Something went wrong while submitting your request. Please try again later.',
  };
}

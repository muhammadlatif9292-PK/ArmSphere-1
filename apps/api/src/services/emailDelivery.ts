import { logger } from "@armsphere/core";
import env from "../config/env.js";

export interface PasswordResetEmailPayload {
  to: string;
  resetToken: string;
  expiresAt: Date;
}

export interface EmailVerificationEmailPayload {
  to: string;
  verifyToken: string;
  expiresAt: Date;
}

export interface WaitlistVerificationEmailPayload {
  to: string;
  verifyToken: string;
  expiresAt: Date;
  displayName?: string | null;
}

export interface WaitlistClaimEmailPayload {
  to: string;
  claimToken: string;
  expiresAt: Date;
  position: number;
  founder: boolean;
  founderNumber: number | null;
}

interface CapturedEmails {
  passwordResets: PasswordResetEmailPayload[];
  emailVerifications: EmailVerificationEmailPayload[];
  waitlistVerifications: WaitlistVerificationEmailPayload[];
  waitlistClaims: WaitlistClaimEmailPayload[];
}

interface OutboundEmailMessage {
  to: string;
  subject: string;
  text: string;
  html: string;
}

function escapeHtml(value: string): string {
  return value
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function resolveBaseUrl(): string {
  const configured = (env.APP_PUBLIC_URL || "https://armsphere.com").trim().replace(/\/+$/, "");
  try {
    const parsed = new URL(configured);
    if (parsed.protocol === "https:" || parsed.protocol === "http:") {
      return parsed.toString().replace(/\/+$/, "");
    }
  } catch {
    // fall through to default
  }
  return "https://armsphere.com";
}

function resolveSender(): { formatted: string; email: string; name?: string } {
  const raw = (env.EMAIL_FROM || "ArmSphere <no-reply@armsphere.com>").trim();
  const match = raw.match(/^(.*)<([^>]+)>$/);
  if (match) {
    const name = match[1].trim().replace(/^["']|["']$/g, "");
    const email = match[2].trim();
    return { formatted: raw, email, name: name || undefined };
  }
  return { formatted: raw, email: raw };
}

/**
 * Out-of-band credential delivery boundary.
 *
 * SECURITY INVARIANT: one-time credentials (password-reset tokens, email
 * verification tokens) may ONLY leave the system through this service. They
 * must never appear in API responses, audit logs, or application logs.
 *
 * Supports real transactional delivery via Resend (RESEND_API_KEY) or
 * SendGrid (SENDGRID_API_KEY). Fails closed in production if no provider key
 * is configured so password resets never silently succeed without delivery.
 */
export class EmailDeliveryService {
  private static testCapture: CapturedEmails | null = null;

  /**
   * Test-only capture hook. Records payloads so integration tests can complete
   * credential flows without a real mailbox. Never used in production paths.
   */
  static enableTestCapture(): void {
    this.testCapture = {
      passwordResets: [],
      emailVerifications: [],
      waitlistVerifications: [],
      waitlistClaims: [],
    };
  }

  static getCapturedEmailsForTesting(): CapturedEmails {
    return (
      this.testCapture ?? {
        passwordResets: [],
        emailVerifications: [],
        waitlistVerifications: [],
        waitlistClaims: [],
      }
    );
  }

  static disableTestCapture(): void {
    this.testCapture = null;
  }

  /**
   * Returns true when a real transactional email provider key is present.
   * Safe for status/readiness display; never exposes key contents.
   */
  static hasLiveProviderConfigured(): boolean {
    return Boolean(env.RESEND_API_KEY?.trim() || env.SENDGRID_API_KEY?.trim());
  }

  /**
   * Returns true when outbound email dispatch can proceed (live provider key,
   * active test-capture hook, or non-production fallback mode).
   */
  static isConfigured(): boolean {
    return this.testCapture !== null || this.hasLiveProviderConfigured() || env.NODE_ENV !== "production";
  }

  private static async dispatchViaProvider(
    message: OutboundEmailMessage,
    metadata: {
      kind: "password_reset" | "email_verification" | "waitlist_verification" | "waitlist_claim";
      to: string;
      expiresAt: Date;
    }
  ): Promise<void> {
    const resendKey = env.RESEND_API_KEY?.trim();
    const sendgridKey = env.SENDGRID_API_KEY?.trim();
    const sender = resolveSender();

    if (resendKey) {
      const response = await fetch("https://api.resend.com/emails", {
        method: "POST",
        headers: {
          Authorization: `Bearer ${resendKey}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          from: sender.formatted,
          to: [message.to],
          subject: message.subject,
          text: message.text,
          html: message.html,
        }),
      });

      if (!response.ok) {
        const errBody = await response.text().catch(() => "");
        logger.error(
          { provider: "resend", status: response.status, kind: metadata.kind, to: metadata.to },
          "Transactional email delivery failed"
        );
        throw new Error(`Email delivery via Resend failed (HTTP ${response.status}): ${errBody.slice(0, 200)}`);
      }

      logger.info(
        { provider: "resend", kind: metadata.kind, to: metadata.to, expiresAt: metadata.expiresAt },
        "Transactional email dispatched via Resend"
      );
      return;
    }

    if (sendgridKey) {
      const response = await fetch("https://api.sendgrid.com/v3/mail/send", {
        method: "POST",
        headers: {
          Authorization: `Bearer ${sendgridKey}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          personalizations: [{ to: [{ email: message.to }] }],
          from: sender.name ? { email: sender.email, name: sender.name } : { email: sender.email },
          subject: message.subject,
          content: [
            { type: "text/plain", value: message.text },
            { type: "text/html", value: message.html },
          ],
        }),
      });

      if (!response.ok) {
        const errBody = await response.text().catch(() => "");
        logger.error(
          { provider: "sendgrid", status: response.status, kind: metadata.kind, to: metadata.to },
          "Transactional email delivery failed"
        );
        throw new Error(`Email delivery via SendGrid failed (HTTP ${response.status}): ${errBody.slice(0, 200)}`);
      }

      logger.info(
        { provider: "sendgrid", kind: metadata.kind, to: metadata.to, expiresAt: metadata.expiresAt },
        "Transactional email dispatched via SendGrid"
      );
      return;
    }

    if (env.NODE_ENV === "production") {
      logger.error(
        { kind: metadata.kind, to: metadata.to },
        "No transactional email provider configured (set RESEND_API_KEY or SENDGRID_API_KEY)"
      );
      throw new Error("Transactional email provider is not configured in production.");
    }

    // Non-production fallback: log delivery metadata only (NEVER log tokens).
    logger.warn(
      { provider: "none", kind: metadata.kind, to: metadata.to, expiresAt: metadata.expiresAt },
      "No email provider key configured; skipping live dispatch in non-production"
    );
  }

  static async sendPasswordResetEmail(payload: PasswordResetEmailPayload): Promise<void> {
    if (this.testCapture) {
      this.testCapture.passwordResets.push(payload);
      logger.info(
        { to: payload.to, expiresAt: payload.expiresAt, mode: "test_capture" },
        "Password reset email captured for testing"
      );
      return;
    }

    const baseUrl = resolveBaseUrl();
    const resetLink = `${baseUrl}/auth/reset-password?token=${encodeURIComponent(payload.resetToken)}`;
    const expiryIso = payload.expiresAt.toISOString();

    await this.dispatchViaProvider(
      {
        to: payload.to,
        subject: "ArmSphere Password Reset Request",
        text: [
          "We received a request to reset your ArmSphere account password.",
          "",
          `Reset link: ${resetLink}`,
          `Reset code: ${payload.resetToken}`,
          `Expires at: ${expiryIso}`,
          "",
          "If you did not request this reset, you can safely ignore this email.",
        ].join("\n"),
        html: [
          "<div style=\"font-family:sans-serif;max-width:560px;margin:0 auto;padding:24px;\">",
          "<h2>Reset your ArmSphere password</h2>",
          "<p>We received a request to reset the password for your ArmSphere account.</p>",
          `<p><a href="${escapeHtml(resetLink)}" style="display:inline-block;padding:12px 20px;background:#111827;color:#ffffff;text-decoration:none;border-radius:6px;">Reset Password</a></p>`,
          `<p>Or paste this one-time token in the app: <code>${escapeHtml(payload.resetToken)}</code></p>`,
          `<p style="color:#6b7280;font-size:12px;">This token expires at ${escapeHtml(expiryIso)}. If you did not request a reset, ignore this email.</p>`,
          "</div>",
        ].join(""),
      },
      { kind: "password_reset", to: payload.to, expiresAt: payload.expiresAt }
    );
  }

  static async sendEmailVerificationEmail(payload: EmailVerificationEmailPayload): Promise<void> {
    if (this.testCapture) {
      this.testCapture.emailVerifications.push(payload);
      logger.info(
        { to: payload.to, expiresAt: payload.expiresAt, mode: "test_capture" },
        "Email verification message captured for testing"
      );
      return;
    }

    const baseUrl = resolveBaseUrl();
    const verifyLink = `${baseUrl}/auth/verify-email?token=${encodeURIComponent(payload.verifyToken)}`;
    const expiryIso = payload.expiresAt.toISOString();

    await this.dispatchViaProvider(
      {
        to: payload.to,
        subject: "Verify your ArmSphere email address",
        text: [
          "Please verify your email address for your ArmSphere account.",
          "",
          `Verification link: ${verifyLink}`,
          `Verification code: ${payload.verifyToken}`,
          `Expires at: ${expiryIso}`,
          "",
          "If you did not create an ArmSphere account, you can ignore this email.",
        ].join("\n"),
        html: [
          "<div style=\"font-family:sans-serif;max-width:560px;margin:0 auto;padding:24px;\">",
          "<h2>Verify your ArmSphere email</h2>",
          "<p>Confirm your email address to secure your ArmSphere account.</p>",
          `<p><a href="${escapeHtml(verifyLink)}" style="display:inline-block;padding:12px 20px;background:#111827;color:#ffffff;text-decoration:none;border-radius:6px;">Verify Email</a></p>`,
          `<p>Or paste this verification code in the app: <code>${escapeHtml(payload.verifyToken)}</code></p>`,
          `<p style="color:#6b7280;font-size:12px;">This code expires at ${escapeHtml(expiryIso)}.</p>`,
          "</div>",
        ].join(""),
      },
      { kind: "email_verification", to: payload.to, expiresAt: payload.expiresAt }
    );
  }

  static async sendWaitlistVerificationEmail(payload: WaitlistVerificationEmailPayload): Promise<void> {
    if (this.testCapture) {
      this.testCapture.waitlistVerifications.push(payload);
      logger.info(
        { to: payload.to, expiresAt: payload.expiresAt, mode: "test_capture" },
        "Waitlist verification email captured for testing"
      );
      return;
    }

    const baseUrl = resolveBaseUrl();
    const verifyLink = `${baseUrl}/waitlist/verify?token=${encodeURIComponent(payload.verifyToken)}`;
    const expiryIso = payload.expiresAt.toISOString();
    const greeting = payload.displayName?.trim()
      ? `Hi ${payload.displayName.trim()},`
      : "Hi,";

    await this.dispatchViaProvider(
      {
        to: payload.to,
        subject: "Confirm your ArmSphere waitlist spot",
        text: [
          greeting,
          "",
          "Thanks for joining the ArmSphere early-access waitlist.",
          "Open the link below and click the confirmation button to verify your email and receive your waitlist position:",
          "",
          verifyLink,
          "",
          `This link expires at ${expiryIso}.`,
          "If you did not request to join the ArmSphere waitlist, you can ignore this email.",
        ].join("\n"),
        html: [
          "<div style=\"font-family:sans-serif;max-width:560px;margin:0 auto;padding:24px;\">",
          "<h2>Confirm your ArmSphere waitlist spot</h2>",
          `<p>${escapeHtml(greeting)}</p>`,
          "<p>Thanks for joining the ArmSphere early-access waitlist. Open the link below and click the confirmation button to verify your email and reserve your spot.</p>",
          `<p><a href="${escapeHtml(verifyLink)}" style="display:inline-block;padding:12px 20px;background:#111827;color:#ffffff;text-decoration:none;border-radius:6px;">Continue to Confirmation</a></p>`,
          `<p style="color:#6b7280;font-size:12px;">This link expires at ${escapeHtml(expiryIso)}. Opening the link alone will not consume it—you will confirm on the page.</p>`,
          "</div>",
        ].join(""),
      },
      { kind: "waitlist_verification", to: payload.to, expiresAt: payload.expiresAt }
    );
  }

  static async sendWaitlistClaimEmail(payload: WaitlistClaimEmailPayload): Promise<void> {
    if (this.testCapture) {
      this.testCapture.waitlistClaims.push(payload);
      logger.info(
        { to: payload.to, expiresAt: payload.expiresAt, mode: "test_capture" },
        "Waitlist claim email captured for testing"
      );
      return;
    }

    const baseUrl = resolveBaseUrl();
    const claimLink = `${baseUrl}/claim?token=${encodeURIComponent(payload.claimToken)}`;
    const expiryIso = payload.expiresAt.toISOString();
    const cohortLine =
      payload.founder && payload.founderNumber !== null
        ? `Founder #${String(payload.founderNumber).padStart(3, "0")}`
        : `Launch Wave eligible (position #${payload.position})`;

    await this.dispatchViaProvider(
      {
        to: payload.to,
        subject: "Claim your ArmSphere early-access reward",
        text: [
          `Your verified waitlist status: ${cohortLine}.`,
          "",
          "Sign in to your ArmSphere account with this email address and use the link or one-time claim code below:",
          "",
          `Claim link: ${claimLink}`,
          `Claim code: ${payload.claimToken}`,
          `Expires at: ${expiryIso}`,
          "",
          "If you did not request this claim email, you can ignore it.",
        ].join("\n"),
        html: [
          "<div style=\"font-family:sans-serif;max-width:560px;margin:0 auto;padding:24px;\">",
          "<h2>Claim your ArmSphere early-access reward</h2>",
          `<p>Your verified waitlist status: <strong>${escapeHtml(cohortLine)}</strong>.</p>`,
          "<p>Sign in to ArmSphere with this email address and use the link or one-time claim code below to link your spot.</p>",
          `<p><a href="${escapeHtml(claimLink)}" style="display:inline-block;padding:12px 20px;background:#111827;color:#ffffff;text-decoration:none;border-radius:6px;">Claim Reward</a></p>`,
          `<p>One-time claim code: <code>${escapeHtml(payload.claimToken)}</code></p>`,
          `<p style="color:#6b7280;font-size:12px;">This code expires at ${escapeHtml(expiryIso)}. Do not share it.</p>`,
          "</div>",
        ].join(""),
      },
      { kind: "waitlist_claim", to: payload.to, expiresAt: payload.expiresAt }
    );
  }
}

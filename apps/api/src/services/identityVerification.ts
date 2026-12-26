import crypto from "crypto";
import { and, desc, eq, gt, isNull, ne, sql } from "drizzle-orm";
import { db } from "../config/db.js";
import env from "../config/env.js";
import {
  athleteDocuments,
  athleteProfiles,
  athleteVerifications,
  auditLogs,
  notifications,
  phoneOtpChallenges,
  userDeviceBindings,
  users,
} from "@armsphere/db-schema";
import {
  BadRequestError,
  ConflictError,
  ForbiddenError,
  NotFoundError,
  TooManyRequestsError,
  logger,
} from "@armsphere/core";
import {
  IdentityReviewDecision,
  IdentityVerificationStatus,
  PhoneOtpPurpose,
  PhoneVerificationStatus,
  UserRole,
} from "@armsphere/types";
import { auditLedgerService } from "./auditLedger.js";
import { StorageService } from "./storage.js";
import { WhatsAppOtpProvider } from "./whatsappOtpProvider.js";
import { rootDbError } from '../utils/dbErrors.js';

// ---------------------------------------------------------------------------
// Constants & Policy
// ---------------------------------------------------------------------------

export const OTP_TTL_MS = 5 * 60 * 1000; // 5 minutes
export const OTP_MAX_ATTEMPTS = 5;
export const OTP_RESEND_COOLDOWN_MS = 60 * 1000; // 60 seconds
export const OTP_PHONE_WINDOW_MS = 15 * 60 * 1000; // 15 minutes
export const OTP_PHONE_MAX_PER_WINDOW = 5;
export const OTP_SIGNAL_MAX_PER_WINDOW = 10;

export const PRIVACY_POLICY_VERSION = "2026-12-v2";

export function isPhoneOtpRequired(): boolean {
  return process.env.VERIFICATION_REQUIRE_PHONE_OTP === "true" || env.VERIFICATION_REQUIRE_PHONE_OTP === true;
}

export function isCnicRequired(): boolean {
  return process.env.VERIFICATION_REQUIRE_CNIC === "true" || env.VERIFICATION_REQUIRE_CNIC === true;
}

export function isFaceVideoVerificationEnabled(): boolean {
  if (process.env.FACE_VIDEO_VERIFICATION_ENABLED === "false") return false;
  return env.FACE_VIDEO_VERIFICATION_ENABLED !== false;
}

const FACE_VIDEO_DOC_TYPE = "FACE_VIDEO";
const FACE_VIDEO_RETENTION_POLICY = "RETAIN_UNTIL_ADMIN_ZIP_PURGE";

export const AUTHORIZED_IDENTITY_REVIEW_ROLES: readonly UserRole[] = [
  UserRole.SYSTEM_ADMIN,
  UserRole.NATIONAL_DIRECTOR,
  UserRole.PROVINCIAL_DIRECTOR,
  UserRole.COMPLIANCE_OFFICER,
];

// Ephemeral in-memory rate-limit sliding window + per-CNIC concurrency mutex
// (complements PostgreSQL partial unique indexes so concurrent requests on the
// same instance serialize cleanly even in mocked in-memory test suites).
const otpRateBuckets = new Map<string, number[]>();
const activeCnicSubmissionLocks = new Set<string>();

export function resetIdentityRateLimitersForTest(): void {
  if (process.env.NODE_ENV === "test" || process.env.VITEST === "true") {
    otpRateBuckets.clear();
    activeCnicSubmissionLocks.clear();
  }
}

function getHmacSecret(): string {
  const secret = env.IDENTITY_HMAC_SECRET || env.JWT_ACCESS_SECRET;
  if (!secret || secret.length < 32) {
    throw new Error("Server IDENTITY_HMAC_SECRET is not configured securely.");
  }
  return secret;
}

// ---------------------------------------------------------------------------
// Pure Normalization, Hashing & Eligibility Helpers
// ---------------------------------------------------------------------------

/**
 * Normalizes Pakistani mobile numbers into canonical E.164 `+923XXXXXXXXX`.
 * Accepts:
 * - Local format: `03001234567`, `0300-1234567`, `0300 123 4567`
 * - International format: `+923001234567`, `00923001234567`, `923001234567`
 */
export function normalizePakistaniPhone(rawInput: string): string {
  const cleaned = rawInput.trim().replace(/[\s\-().]/g, "");
  if (!cleaned) {
    throw new BadRequestError("Pakistani mobile number is required.", {
      code: "INVALID_PAKISTANI_PHONE",
    });
  }

  let normalized = cleaned;
  if (normalized.startsWith("0092")) {
    normalized = `+92${normalized.slice(4)}`;
  } else if (normalized.startsWith("+92")) {
    // Keep as-is
  } else if (normalized.startsWith("92") && normalized.length === 12) {
    normalized = `+${normalized}`;
  } else if (normalized.startsWith("03") && normalized.length === 11) {
    normalized = `+92${normalized.slice(1)}`;
  } else if (normalized.startsWith("3") && normalized.length === 10) {
    normalized = `+92${normalized}`;
  }

  if (!/^\+923\d{9}$/.test(normalized)) {
    throw new BadRequestError(
      "Enter a valid Pakistani mobile number (e.g. 03001234567 or +923001234567).",
      { code: "INVALID_PAKISTANI_PHONE" }
    );
  }

  return normalized;
}

export function maskPhoneE164(phoneE164: string | null | undefined): string | null {
  if (!phoneE164) return null;
  if (phoneE164.length < 8) return "****";
  return `${phoneE164.slice(0, 6)}****${phoneE164.slice(-3)}`;
}

/**
 * Normalizes a Pakistani CNIC to 13 consecutive digits and validates structure.
 * Never logs or persists the complete raw CNIC.
 */
export function normalizePakistaniCnic(rawInput: string): {
  digits13: string;
  last4: string;
  masked: string;
} {
  const digits = rawInput.replace(/[\s\-]/g, "");
  if (!/^\d{13}$/.test(digits)) {
    throw new BadRequestError(
      "Enter a valid 13-digit Pakistani CNIC number (e.g. 35202-1234567-1).",
      { code: "INVALID_CNIC_FORMAT" }
    );
  }
  if (/^(\d)\1{12}$/.test(digits) || digits.startsWith("0")) {
    throw new BadRequestError(
      "The entered CNIC number is not structurally valid.",
      { code: "INVALID_CNIC_FORMAT" }
    );
  }
  const last4 = digits.slice(-4);
  return {
    digits13: digits,
    last4,
    masked: `*****-****${last4.slice(0, 3)}-${last4.slice(3)}`,
  };
}

export function formatMaskedCnicFromLast4(last4: string | null | undefined): string | null {
  if (!last4 || last4.length !== 4) return null;
  return `*****-****${last4.slice(0, 3)}-${last4.slice(3)}`;
}

export function computeKeyedHash(domain: "phone" | "cnic" | "otp", value: string): string {
  return crypto
    .createHmac("sha256", getHmacSecret())
    .update(`${domain}:${value}`)
    .digest("hex");
}

export function normalizeComparableName(name: string | null | undefined): string {
  return (name || "")
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9\s]/g, " ")
    .replace(/\s+/g, " ");
}

/**
 * Normalizes legacy DB statuses (`PENDING`, `SUSPENDED`) to explicit Pass 2
 * identity statuses while preserving exact transitions.
 */
export function normalizeIdentityStatus(
  rawStatus: string | null | undefined
): IdentityVerificationStatus {
  const upper = (rawStatus || "UNVERIFIED").toString().trim().toUpperCase();
  switch (upper) {
    case "VERIFIED":
      return IdentityVerificationStatus.VERIFIED;
    case "PENDING":
    case "PENDING_REVIEW":
      return IdentityVerificationStatus.PENDING_REVIEW;
    case "REJECTED":
    case "SUSPENDED":
      return IdentityVerificationStatus.REJECTED;
    case "NEEDS_RESUBMISSION":
      return IdentityVerificationStatus.NEEDS_RESUBMISSION;
    default:
      return IdentityVerificationStatus.UNVERIFIED;
  }
}

export function normalizePhoneStatus(
  rawStatus: string | null | undefined
): PhoneVerificationStatus {
  return (rawStatus || "").toString().trim().toUpperCase() === "VERIFIED"
    ? PhoneVerificationStatus.VERIFIED
    : PhoneVerificationStatus.UNVERIFIED;
}

/**
 * Calculates full completed years of age on a specific competition date.
 */
export function calculateAgeOnDate(dob: Date, onDate: Date): number {
  let age = onDate.getUTCFullYear() - dob.getUTCFullYear();
  const monthDiff = onDate.getUTCMonth() - dob.getUTCMonth();
  if (
    monthDiff < 0 ||
    (monthDiff === 0 && onDate.getUTCDate() < dob.getUTCDate())
  ) {
    age--;
  }
  return age;
}

/**
 * Evaluates event age eligibility strictly from the event's configured rules
 * (never inventing hardcoded Junior/Senior/Masters thresholds).
 */
export function evaluateEventAgeEligibility(params: {
  dateOfBirth: Date | null | undefined;
  competitionDate: Date;
  division?: string;
  eventStep1Config?: Record<string, any> | null;
}): {
  eligible: boolean;
  ageOnCompetitionDate: number | null;
  appliedRule: { minAge?: number; maxAge?: number; source: string } | null;
  reason?: string;
} {
  const { dateOfBirth, competitionDate, division, eventStep1Config } = params;
  const ageOnDate = dateOfBirth ? calculateAgeOnDate(dateOfBirth, competitionDate) : null;

  if (!eventStep1Config || typeof eventStep1Config !== "object") {
    return { eligible: true, ageOnCompetitionDate: ageOnDate, appliedRule: null };
  }

  // Look for explicit division-specific rule in step1Config.ageRules or top-level minAge/maxAge.
  let minAge: number | undefined;
  let maxAge: number | undefined;
  let source = "event_config";

  const ageRules = eventStep1Config.ageRules;
  if (division && ageRules && typeof ageRules === "object") {
    const divKey = division.trim().toUpperCase();
    const matched =
      ageRules[divKey] ??
      ageRules[division.trim()] ??
      (Array.isArray(ageRules)
        ? ageRules.find(
            (r: any) =>
              r &&
              typeof r === "object" &&
              (r.division || "").toString().trim().toUpperCase() === divKey
          )
        : undefined);
    if (matched && typeof matched === "object") {
      if (typeof matched.minAge === "number" && Number.isFinite(matched.minAge)) {
        minAge = matched.minAge;
      }
      if (typeof matched.maxAge === "number" && Number.isFinite(matched.maxAge)) {
        maxAge = matched.maxAge;
      }
      source = `division_rule:${divKey}`;
    }
  }

  if (minAge === undefined && typeof eventStep1Config.minAge === "number") {
    minAge = eventStep1Config.minAge;
  }
  if (maxAge === undefined && typeof eventStep1Config.maxAge === "number") {
    maxAge = eventStep1Config.maxAge;
  }

  if (minAge === undefined && maxAge === undefined) {
    return { eligible: true, ageOnCompetitionDate: ageOnDate, appliedRule: null };
  }

  if (ageOnDate === null) {
    return {
      eligible: false,
      ageOnCompetitionDate: null,
      appliedRule: { minAge, maxAge, source },
      reason: "A verified date of birth is required to confirm event age eligibility.",
    };
  }

  if (minAge !== undefined && ageOnDate < minAge) {
    return {
      eligible: false,
      ageOnCompetitionDate: ageOnDate,
      appliedRule: { minAge, maxAge, source },
      reason: `Event rules require athletes to be at least ${minAge} years old on competition day (calculated age: ${ageOnDate}).`,
    };
  }

  if (maxAge !== undefined && ageOnDate > maxAge) {
    return {
      eligible: false,
      ageOnCompetitionDate: ageOnDate,
      appliedRule: { minAge, maxAge, source },
      reason: `Event rules require athletes to be at most ${maxAge} years old on competition day (calculated age: ${ageOnDate}).`,
    };
  }

  return {
    eligible: true,
    ageOnCompetitionDate: ageOnDate,
    appliedRule: { minAge, maxAge, source },
  };
}

function checkRateBucket(key: string, windowMs: number, maxRequests: number): number | null {
  const now = Date.now();
  const timestamps = (otpRateBuckets.get(key) || []).filter((t) => now - t < windowMs);
  if (timestamps.length >= maxRequests) {
    const oldest = timestamps[0];
    const retryAfterMs = Math.max(1000, windowMs - (now - oldest));
    otpRateBuckets.set(key, timestamps);
    return Math.ceil(retryAfterMs / 1000);
  }
  timestamps.push(now);
  otpRateBuckets.set(key, timestamps);
  return null;
}

function peekCooldownSeconds(key: string, cooldownMs: number): number | null {
  const now = Date.now();
  const timestamps = otpRateBuckets.get(key) || [];
  if (timestamps.length === 0) return null;
  const last = timestamps[timestamps.length - 1];
  const elapsed = now - last;
  if (elapsed < cooldownMs) {
    return Math.ceil((cooldownMs - elapsed) / 1000);
  }
  return null;
}

// ---------------------------------------------------------------------------
// Identity Verification Service
// ---------------------------------------------------------------------------

export class IdentityVerificationService {
  /**
   * Transparent privacy, security, and retention disclosure presented to athletes
   * prior to phone or CNIC/selfie submission.
   */
  static getPrivacyAndRetentionDisclosure() {
    return {
      policyVersion: PRIVACY_POLICY_VERSION,
      summary: {
        whyNeeded:
          "Phone verification and identity review prevent duplicate athlete accounts, protect fair bracket seeding, and confirm tournament eligibility.",
        whatIsCollected: [
          "Your Pakistani WhatsApp mobile number (normalized to +923XXXXXXXXX).",
          "Your full legal name, 13-digit CNIC number (stored only as a keyed cryptographic hash and last 4 digits), and date of birth.",
          "A freshly captured front photograph of your CNIC and a live camera selfie.",
        ],
        whoCanReview:
          "Only authorized ArmSphere federation administrators and compliance officers (within applicable provincial jurisdiction) can view submitted photographs during review.",
        howProtected:
          "Photographs are stripped of camera EXIF/GPS metadata, stored in private encrypted storage with no public URLs, and accessed only through short-lived authorized admin links.",
        whenDeleted:
          "Raw CNIC and selfie photographs are automatically deleted from private storage immediately after your review is approved (and after final rejection according to server retention settings). Only minimal verification status and audit records are retained.",
        howToCorrectOrChangePhone:
          "If your submission is rejected or requires resubmission, you can update and resubmit directly from your Athlete Passport. Legitimate phone number changes or SIM reassignments are supported through Settings or Account Recovery without permanently banning your previous number.",
        honestVerificationScope:
          "Phone OTP verifies control of your WhatsApp number. On-device CNIC text reading assists form entry only. Admin approval confirms human review of your submitted documents by an authorized ArmSphere administrator — ArmSphere does not claim NADRA government biometric verification or automated facial recognition.",
      },
      preLaunchReviewChecklist: [
        "Confirm applicable Pakistani data-protection / personal data processing consent wording with legal counsel.",
        "Confirm WhatsApp Business Account & approved Meta Authentication OTP template in Meta Business Manager.",
        "Confirm private Backblaze B2 / S3 bucket ACLs block all public reads and enforce lifecycle purge rules.",
      ],
    };
  }

  /**
   * Returns separate, explicit authentication / phone / identity / event-eligibility
   * status records for the authenticated user.
   */
  static async getStatusForUser(userId: string) {
    const [user] = await db
      .select()
      .from(users)
      .where(eq(users.id, userId))
      .limit(1);

    if (!user) {
      throw new NotFoundError("User account not found.");
    }

    const [profile] = await db
      .select()
      .from(athleteProfiles)
      .where(and(eq(athleteProfiles.userId, userId), eq(athleteProfiles.isDeleted, false)))
      .limit(1);

    const [verification] = await db
      .select()
      .from(athleteVerifications)
      .where(eq(athleteVerifications.athleteId, userId))
      .limit(1);

    const phoneRequired = isPhoneOtpRequired();
    const cnicRequired = isCnicRequired();
    const faceVideoEnabled = isFaceVideoVerificationEnabled();
    const phoneStatus = normalizePhoneStatus((user as any).phoneVerificationStatus);
    const identityStatus = normalizeIdentityStatus(verification?.status);
    const officialEventEligible =
      (!phoneRequired || phoneStatus === PhoneVerificationStatus.VERIFIED) &&
      identityStatus === IdentityVerificationStatus.VERIFIED;

    let nextRequiredStep:
      | "VERIFY_PHONE"
      | "SUBMIT_IDENTITY"
      | "SUBMIT_FACE_VIDEO"
      | "WAIT_ADMIN_REVIEW"
      | "RESUBMIT_IDENTITY"
      | "RESUBMIT_FACE_VIDEO"
      | "NONE" = "NONE";
    if (phoneRequired && phoneStatus !== PhoneVerificationStatus.VERIFIED) {
      nextRequiredStep = "VERIFY_PHONE";
    } else if (identityStatus === IdentityVerificationStatus.UNVERIFIED) {
      nextRequiredStep = !cnicRequired && faceVideoEnabled ? "SUBMIT_FACE_VIDEO" : "SUBMIT_IDENTITY";
    } else if (identityStatus === IdentityVerificationStatus.PENDING_REVIEW) {
      nextRequiredStep = "WAIT_ADMIN_REVIEW";
    } else if (
      identityStatus === IdentityVerificationStatus.REJECTED ||
      identityStatus === IdentityVerificationStatus.NEEDS_RESUBMISSION
    ) {
      nextRequiredStep = !cnicRequired && faceVideoEnabled ? "RESUBMIT_FACE_VIDEO" : "RESUBMIT_IDENTITY";
    }

    return {
      accountAuthenticated: true,
      userId: user.id,
      verificationMode: !phoneRequired && !cnicRequired ? "FACE_VIDEO_ONLY" : "LEGACY_MULTI_TIER",
      effectiveIdentityMethod: !cnicRequired && faceVideoEnabled ? "FACE_VIDEO" : "CNIC_AND_SELFIE",
      phoneVerificationRequired: phoneRequired,
      cnicRequired,
      faceVideoVerificationEnabled: faceVideoEnabled,
      phoneVerificationStatus: phoneStatus,
      maskedPhoneNumber: maskPhoneE164((user as any).phoneNumberE164),
      phoneVerifiedAt: (user as any).phoneVerifiedAt ?? null,
      identityVerificationStatus: identityStatus,
      officialEventEligible,
      nextRequiredStep,
      verifiedAthleteBadge: identityStatus === IdentityVerificationStatus.VERIFIED,
      maskedCnic: formatMaskedCnicFromLast4((verification as any)?.cnicLast4),
      submittedFullName: (verification as any)?.submittedFullName ?? null,
      submittedDateOfBirth: (verification as any)?.submittedDateOfBirth ?? null,
      profileDisplayName: profile?.displayName ?? user.fullName,
      rejectionReason: verification?.rejectionReason ?? null,
      resubmissionRequestedFields: Array.isArray((verification as any)?.resubmissionRequestedFields)
        ? (verification as any).resubmissionRequestedFields
        : [],
      submittedAt: (verification as any)?.submittedAt ?? null,
      reviewedAt: (verification as any)?.reviewedAt ?? null,
      imagesPurgedAt: (verification as any)?.imagesPurgedAt ?? null,
      whatsappProviderConfigured: WhatsAppOtpProvider.isConfigured(),
    };
  }

  // =========================================================================
  // TIER 1 — PAKISTANI WHATSAPP PHONE VERIFICATION & DEVICE BINDING
  // =========================================================================

  static async recordDeviceSignal(params: {
    userId: string;
    installId?: string;
    platform?: string;
    attestationSignal?: string;
  }): Promise<{ sharedDeviceAccountsCount: number; riskScore: number }> {
    const cleanInstallId = params.installId?.trim();
    if (!cleanInstallId) {
      return { sharedDeviceAccountsCount: 0, riskScore: 0 };
    }

    // Count distinct accounts observed on this app-install ID (anti-abuse signal only; never auto-bans).
    const existingOnInstall = await db
      .select()
      .from(userDeviceBindings)
      .where(
        and(
          eq(userDeviceBindings.installId, cleanInstallId),
          isNull(userDeviceBindings.revokedAt)
        )
      );

    const distinctOtherUsers = new Set(
      existingOnInstall.filter((r) => r.userId !== params.userId).map((r) => r.userId)
    );
    const sharedCount = distinctOtherUsers.size;
    // Advisory risk score: 0 for single-account install, moderate increment if shared across >=2 other accounts
    const riskScore = Math.min(100, sharedCount * 25);

    const existingSelf = existingOnInstall.find((r) => r.userId === params.userId);
    const now = new Date();
    if (existingSelf) {
      await db
        .update(userDeviceBindings)
        .set({
          platform: params.platform?.trim().slice(0, 32) || existingSelf.platform,
          attestationSignal:
            params.attestationSignal?.trim().slice(0, 128) || existingSelf.attestationSignal,
          riskScore,
          lastSeenAt: now,
        })
        .where(eq(userDeviceBindings.id, existingSelf.id));
    } else {
      await db.insert(userDeviceBindings).values({
        userId: params.userId,
        installId: cleanInstallId.slice(0, 128),
        platform: params.platform?.trim().slice(0, 32) || "unknown",
        attestationSignal: params.attestationSignal?.trim().slice(0, 128) || null,
        riskScore,
        lastSeenAt: now,
      });
    }

    return { sharedDeviceAccountsCount: sharedCount, riskScore };
  }

  static async requestPhoneOtp(params: {
    userId: string;
    phoneNumber: string;
    purpose?: PhoneOtpPurpose;
    installId?: string;
    platform?: string;
    attestationSignal?: string;
    ipAddress?: string;
    userAgent?: string;
  }) {
    const purpose = params.purpose ?? PhoneOtpPurpose.VERIFY_PHONE;
    const phoneE164 = normalizePakistaniPhone(params.phoneNumber);
    const phoneHash = computeKeyedHash("phone", phoneE164);
    const maskedPhone = maskPhoneE164(phoneE164)!;

    // 1. Verify requesting user exists and is active
    const [requester] = await db
      .select()
      .from(users)
      .where(eq(users.id, params.userId))
      .limit(1);
    if (!requester || !requester.isActive) {
      throw new NotFoundError("Active user account not found.");
    }

    // 2. Enforce one verified number per active account (guide to sign-in/recovery instead of duplicate account)
    const activeOwners = await db
      .select()
      .from(users)
      .where(
        and(
          eq(users.phoneNumberHash, phoneHash),
          eq(users.phoneVerificationStatus, PhoneVerificationStatus.VERIFIED),
          eq(users.isActive, true)
        )
      );

    const otherOwner = activeOwners.find((u) => u.id !== params.userId);
    if (otherOwner && purpose !== PhoneOtpPurpose.ACCOUNT_RECOVERY) {
      throw new ConflictError(
        "This Pakistani WhatsApp number is already verified on another active ArmSphere account. Sign in to that account or use Account Recovery if you replaced your phone or SIM.",
        {
          code: "PHONE_ALREADY_VERIFIED_ON_ANOTHER_ACCOUNT",
          details: {
            maskedPhone,
            recommendedAction: "SIGN_IN_OR_RECOVER_ACCOUNT",
          },
        }
      );
    }

    // 3. Enforce resend cooldown (60s) and sliding-window rate limits per phone & IP/install signal
    const phoneCooldownKey = `otp:cooldown:${phoneHash}`;
    const cooldownRetry = peekCooldownSeconds(phoneCooldownKey, OTP_RESEND_COOLDOWN_MS);
    if (cooldownRetry !== null) {
      throw new TooManyRequestsError(
        `Please wait ${cooldownRetry} seconds before requesting another WhatsApp code.`,
        {
          code: "OTP_RESEND_COOLDOWN",
          details: { retryAfterSeconds: cooldownRetry },
        }
      );
    }

    const phoneWindowRetry = checkRateBucket(
      `otp:phone:${phoneHash}`,
      OTP_PHONE_WINDOW_MS,
      OTP_PHONE_MAX_PER_WINDOW
    );
    if (phoneWindowRetry !== null) {
      throw new TooManyRequestsError(
        "Too many verification codes requested for this number. Please try again later.",
        {
          code: "OTP_RATE_LIMITED",
          details: { retryAfterSeconds: phoneWindowRetry },
        }
      );
    }

    const abuseSignalKey = `otp:signal:${params.installId || params.ipAddress || params.userId}`;
    const signalWindowRetry = checkRateBucket(
      abuseSignalKey,
      OTP_PHONE_WINDOW_MS,
      OTP_SIGNAL_MAX_PER_WINDOW
    );
    if (signalWindowRetry !== null) {
      throw new TooManyRequestsError(
        "Too many verification attempts from this device or network. Please try again later.",
        {
          code: "OTP_SIGNAL_RATE_LIMITED",
          details: { retryAfterSeconds: signalWindowRetry },
        }
      );
    }

    // 4. Generate cryptographically secure 6-digit OTP + salted keyed HMAC hash
    const otpCode = crypto.randomInt(0, 1_000_000).toString().padStart(6, "0");
    const otpSalt = crypto.randomBytes(16).toString("hex");
    const otpHash = computeKeyedHash("otp", `${otpSalt}:${phoneHash}:${otpCode}`);
    const expiresAt = new Date(Date.now() + OTP_TTL_MS);

    // 5. Dispatch through official WhatsApp Cloud API BEFORE persisting success (NO false success!)
    const dispatchResult = await WhatsAppOtpProvider.sendAuthenticationOtp({
      toE164: phoneE164,
      otpCode,
      maskedPhone,
    });

    // Stamp resend cooldown only after successful dispatch
    otpRateBuckets.set(phoneCooldownKey, [Date.now()]);

    // 6. Record device anti-abuse signal (never permanently locks out legitimate users)
    const deviceSignal = await this.recordDeviceSignal({
      userId: params.userId,
      installId: params.installId,
      platform: params.platform,
      attestationSignal: params.attestationSignal,
    });

    // 7. Invalidate previous unconsumed challenges for this user/phone/purpose & persist single-use challenge
    const now = new Date();
    const existingPending = await db
      .select()
      .from(phoneOtpChallenges)
      .where(
        and(
          eq(phoneOtpChallenges.phoneHash, phoneHash),
          eq(phoneOtpChallenges.purpose, purpose),
          isNull(phoneOtpChallenges.consumedAt)
        )
      );
    for (const prev of existingPending) {
      await db
        .update(phoneOtpChallenges)
        .set({ consumedAt: now, providerStatus: "SUPERSEDED" })
        .where(eq(phoneOtpChallenges.id, prev.id));
    }

    const [challenge] = await db
      .insert(phoneOtpChallenges)
      .values({
        userId: params.userId,
        phoneE164,
        phoneHash,
        purpose,
        otpSalt,
        otpHash,
        attempts: 0,
        maxAttempts: OTP_MAX_ATTEMPTS,
        expiresAt,
        consumedAt: null,
        providerMessageId: dispatchResult.messageId,
        providerStatus: "DISPATCHED",
        installId: params.installId?.trim().slice(0, 128) || null,
        ipAddress: params.ipAddress?.slice(0, 64) || null,
      })
      .returning();

    // Redacted audit log (never logs OTP or raw phone)
    await db.insert(auditLogs).values({
      userId: params.userId,
      action: "PHONE_OTP_REQUESTED",
      details: {
        challengeId: challenge.id,
        purpose,
        maskedPhone,
        provider: dispatchResult.provider,
        sharedDeviceAccountsCount: deviceSignal.sharedDeviceAccountsCount,
      },
      ipAddress: params.ipAddress,
      userAgent: params.userAgent,
    });

    return {
      challengeId: challenge.id,
      maskedPhone,
      maskedPhoneNumber: maskedPhone,
      purpose,
      expiresAt: expiresAt.toISOString(),
      expiresInSeconds: Math.floor(OTP_TTL_MS / 1000),
      resendCooldownSeconds: Math.floor(OTP_RESEND_COOLDOWN_MS / 1000),
      maxAttempts: OTP_MAX_ATTEMPTS,
      provider: dispatchResult.provider,
    };
  }

  static async verifyPhoneOtp(params: {
    userId: string;
    challengeId: string;
    phoneNumber: string;
    otpCode: string;
    installId?: string;
    platform?: string;
    attestationSignal?: string;
    ipAddress?: string;
    userAgent?: string;
  }) {
    const cleanCode = params.otpCode.trim();
    if (!/^\d{6}$/.test(cleanCode)) {
      throw new BadRequestError("Enter the 6-digit verification code sent to your WhatsApp.", {
        code: "INVALID_OTP_FORMAT",
      });
    }

    const phoneE164 = normalizePakistaniPhone(params.phoneNumber);
    const phoneHash = computeKeyedHash("phone", phoneE164);
    const maskedPhone = maskPhoneE164(phoneE164)!;

    const [challenge] = await db
      .select()
      .from(phoneOtpChallenges)
      .where(eq(phoneOtpChallenges.id, params.challengeId))
      .limit(1);

    if (!challenge || challenge.userId !== params.userId || challenge.phoneHash !== phoneHash) {
      throw new BadRequestError("Verification challenge was not found or does not match this phone number.", {
        code: "OTP_CHALLENGE_NOT_FOUND",
      });
    }

    if (challenge.consumedAt) {
      throw new BadRequestError(
        "This verification code has already been used or superseded. Request a new code.",
        { code: "OTP_ALREADY_USED" }
      );
    }

    const now = new Date();
    if (now > new Date(challenge.expiresAt)) {
      throw new BadRequestError(
        "This verification code has expired. Please request a new code.",
        { code: "OTP_EXPIRED" }
      );
    }

    if (challenge.attempts >= challenge.maxAttempts) {
      throw new TooManyRequestsError(
        "Maximum verification attempts reached for this code. Please request a new code.",
        { code: "OTP_MAX_ATTEMPTS_EXCEEDED" }
      );
    }

    const expectedHash = computeKeyedHash("otp", `${challenge.otpSalt}:${phoneHash}:${cleanCode}`);
    const actualBuf = Buffer.from(challenge.otpHash, "hex");
    const expectedBuf = Buffer.from(expectedHash, "hex");
    const isMatch =
      actualBuf.length === expectedBuf.length &&
      crypto.timingSafeEqual(actualBuf, expectedBuf);

    if (!isMatch) {
      const nextAttempts = challenge.attempts + 1;
      await db
        .update(phoneOtpChallenges)
        .set({ attempts: nextAttempts })
        .where(eq(phoneOtpChallenges.id, challenge.id));

      const remaining = Math.max(0, challenge.maxAttempts - nextAttempts);
      if (remaining === 0) {
        throw new TooManyRequestsError(
          "Maximum verification attempts reached for this code. Please request a new code.",
          {
            code: "OTP_MAX_ATTEMPTS_EXCEEDED",
            details: { remainingAttempts: 0 },
          }
        );
      }

      throw new BadRequestError(
        `Incorrect verification code. ${remaining} attempt${remaining === 1 ? "" : "s"} remaining.`,
        {
          code: "OTP_INVALID",
          details: { remainingAttempts: remaining },
        }
      );
    }

    // Atomic single-use consumption & unique phone binding
    const verifiedResult = await db.transaction(async (tx) => {
      const [freshChallenge] = await tx
        .select()
        .from(phoneOtpChallenges)
        .where(eq(phoneOtpChallenges.id, challenge.id))
        .limit(1);

      if (!freshChallenge || freshChallenge.consumedAt) {
        throw new BadRequestError(
          "This verification code has already been used.",
          { code: "OTP_ALREADY_USED" }
        );
      }

      const activeOwners = await tx
        .select()
        .from(users)
        .where(
          and(
            eq(users.phoneNumberHash, phoneHash),
            eq(users.phoneVerificationStatus, PhoneVerificationStatus.VERIFIED),
            eq(users.isActive, true)
          )
        );
      const otherOwner = activeOwners.find((u) => u.id !== params.userId);
      if (otherOwner) {
        throw new ConflictError(
          "This Pakistani WhatsApp number was already verified on another active account.",
          {
            code: "PHONE_ALREADY_VERIFIED_ON_ANOTHER_ACCOUNT",
            details: {
              maskedPhone,
              recommendedAction: "SIGN_IN_OR_RECOVER_ACCOUNT",
            },
          }
        );
      }

      await tx
        .update(phoneOtpChallenges)
        .set({
          consumedAt: now,
          attempts: freshChallenge.attempts + 1,
          providerStatus: "VERIFIED",
        })
        .where(eq(phoneOtpChallenges.id, challenge.id));

      await tx
        .update(users)
        .set({
          phoneNumberE164: phoneE164,
          phoneNumberHash: phoneHash,
          phoneVerificationStatus: PhoneVerificationStatus.VERIFIED,
          phoneVerifiedAt: now,
          updatedAt: now,
        })
        .where(eq(users.id, params.userId));

      await tx.insert(auditLogs).values({
        userId: params.userId,
        action: "PHONE_VERIFICATION_VERIFIED",
        details: {
          challengeId: challenge.id,
          purpose: challenge.purpose,
          maskedPhone,
        },
        ipAddress: params.ipAddress,
        userAgent: params.userAgent,
      });

      return {
        phoneVerificationStatus: PhoneVerificationStatus.VERIFIED,
        maskedPhoneNumber: maskedPhone,
        phoneVerifiedAt: now.toISOString(),
      };
    });

    await this.recordDeviceSignal({
      userId: params.userId,
      installId: params.installId,
      platform: params.platform,
      attestationSignal: params.attestationSignal,
    });

    try {
      await auditLedgerService.logEvent({
        actorId: params.userId,
        entityType: "USER_PHONE_VERIFICATION",
        entityId: params.userId,
        action: "PHONE_VERIFICATION_VERIFIED",
        payload: { maskedPhone, purpose: challenge.purpose },
      });
    } catch (err) {
      logger.warn({ err }, "Immutable audit event write skipped for phone verification");
    }

    return verifiedResult;
  }

  /**
   * Releases a user's verified phone number to support legitimate phone replacement
   * or SIM reassignment without permanently banning the number.
   */
  static async releaseVerifiedPhone(params: {
    userId: string;
    actorId: string;
    reason?: string;
    ipAddress?: string;
    userAgent?: string;
  }) {
    const [targetUser] = await db
      .select()
      .from(users)
      .where(eq(users.id, params.userId))
      .limit(1);

    if (!targetUser) {
      throw new NotFoundError("User account not found.");
    }

    const previousMasked = maskPhoneE164((targetUser as any).phoneNumberE164);
    const now = new Date();

    await db
      .update(users)
      .set({
        phoneNumberE164: null,
        phoneNumberHash: null,
        phoneVerificationStatus: PhoneVerificationStatus.UNVERIFIED,
        phoneVerifiedAt: null,
        updatedAt: now,
      })
      .where(eq(users.id, params.userId));

    await db.insert(auditLogs).values({
      userId: params.actorId,
      action: "PHONE_VERIFICATION_RELEASED",
      details: {
        targetUserId: params.userId,
        previousMaskedPhone: previousMasked,
        reason: params.reason || "USER_REQUESTED_PHONE_CHANGE",
      },
      ipAddress: params.ipAddress,
      userAgent: params.userAgent,
    });

    return {
      phoneVerificationStatus: PhoneVerificationStatus.UNVERIFIED,
      previousMaskedPhone: previousMasked,
    };
  }

  // =========================================================================
  // TIER 2 — CNIC + LIVE SELFIE IDENTITY SUBMISSION
  // =========================================================================

  static async submitIdentityVerification(params: {
    userId: string;
    cnicNumber: string;
    fullLegalName: string;
    dateOfBirth: string;
    cnicFrontImageBase64: string;
    cnicFrontMimeType: string;
    selfieImageBase64: string;
    selfieMimeType: string;
    ocrExtracted?: {
      cnicNumberDetected?: boolean;
      fullNameDetected?: string | null;
      dateOfBirthDetected?: string | null;
      manualFallbackUsed?: boolean;
    };
    privacyConsentAccepted: boolean;
    ipAddress?: string;
    userAgent?: string;
  }) {
    if (!params.privacyConsentAccepted) {
      throw new BadRequestError(
        "Please review and accept the identity verification privacy & retention notice before submitting.",
        { code: "PRIVACY_CONSENT_REQUIRED" }
      );
    }

    const [user] = await db
      .select()
      .from(users)
      .where(eq(users.id, params.userId))
      .limit(1);

    if (!user || !user.isActive) {
      throw new NotFoundError("User account not found.");
    }

    // Tier 1 prerequisite (only enforced when VERIFICATION_REQUIRE_PHONE_OTP is enabled)
    if (
      isPhoneOtpRequired() &&
      normalizePhoneStatus((user as any).phoneVerificationStatus) !== PhoneVerificationStatus.VERIFIED
    ) {
      throw new ForbiddenError(
        "Verify your Pakistani WhatsApp number before submitting CNIC identity documents.",
        {
          code: "PHONE_VERIFICATION_REQUIRED",
          details: {
            phoneVerificationStatus: PhoneVerificationStatus.UNVERIFIED,
            requiredStep: "VERIFY_PHONE",
          },
        }
      );
    }

    const legalName = params.fullLegalName.trim().replace(/\s+/g, " ");
    if (legalName.length < 3 || legalName.length > 150) {
      throw new BadRequestError("Enter your full legal name as printed on your CNIC.", {
        code: "INVALID_LEGAL_NAME",
      });
    }

    const dob = new Date(params.dateOfBirth);
    if (Number.isNaN(dob.getTime())) {
      throw new BadRequestError("Enter a valid date of birth.", {
        code: "INVALID_DATE_OF_BIRTH",
      });
    }
    const now = new Date();
    const ageNow = calculateAgeOnDate(dob, now);
    if (dob > now || ageNow < 10 || ageNow > 110) {
      throw new BadRequestError("Date of birth is outside acceptable bounds.", {
        code: "INVALID_DATE_OF_BIRTH",
      });
    }

    // Normalize 13-digit CNIC and immediately convert to keyed HMAC + last4 (never store/log raw CNIC)
    const cnicNormalized = normalizePakistaniCnic(params.cnicNumber);
    const cnicHash = computeKeyedHash("cnic", cnicNormalized.digits13);
    const cnicLast4 = cnicNormalized.last4;

    // Decode & upload private CNIC front and live selfie images (validates JPEG/PNG magic bytes & 5MB cap, strips EXIF)
    const cnicBuf = Buffer.from(params.cnicFrontImageBase64, "base64");
    const selfieBuf = Buffer.from(params.selfieImageBase64, "base64");

    const cnicUpload = await StorageService.uploadPrivateIdentityImage(
      "CNIC_FRONT",
      params.cnicFrontMimeType,
      cnicBuf
    );

    let selfieUpload: Awaited<ReturnType<typeof StorageService.uploadPrivateIdentityImage>>;
    try {
      selfieUpload = await StorageService.uploadPrivateIdentityImage(
        "LIVE_SELFIE",
        params.selfieMimeType,
        selfieBuf
      );
    } catch (err) {
      await StorageService.deletePrivateObject(cnicUpload.bucketName, cnicUpload.fileKey).catch(() => {});
      throw err;
    }

    // Serialize concurrent submissions for the exact same CNIC hash on this server node
    if (activeCnicSubmissionLocks.has(cnicHash)) {
      await Promise.allSettled([
        StorageService.deletePrivateObject(cnicUpload.bucketName, cnicUpload.fileKey),
        StorageService.deletePrivateObject(selfieUpload.bucketName, selfieUpload.fileKey),
      ]);
      throw new ConflictError(
        "A verification submission for this CNIC is already being processed. Please wait and try again.",
        { code: "CONCURRENT_CNIC_SUBMISSION" }
      );
    }

    activeCnicSubmissionLocks.add(cnicHash);
    const docsToPurgeAfterCommit: Array<{ bucketName: string; fileKey: string }> = [];

    try {
      const result = await db.transaction(async (tx) => {
        const [profile] = await tx
          .select()
          .from(athleteProfiles)
          .where(and(eq(athleteProfiles.userId, params.userId), eq(athleteProfiles.isDeleted, false)))
          .limit(1);

        // Check existing CNIC ownership across ALL verification rows
        const existingWithSameCnic = await tx
          .select()
          .from(athleteVerifications)
          .where(eq(athleteVerifications.cnicHash, cnicHash));

        const activeConflictOtherAccount = existingWithSameCnic.find((row) => {
          if (row.athleteId === params.userId) return false;
          const normStatus = normalizeIdentityStatus(row.status);
          return (
            normStatus === IdentityVerificationStatus.PENDING_REVIEW ||
            normStatus === IdentityVerificationStatus.VERIFIED
          );
        });

        if (activeConflictOtherAccount) {
          throw new ConflictError(
            "This CNIC is already linked to another active or verified ArmSphere account. Duplicate identities are not permitted; sign in to your existing account or contact support for account recovery.",
            {
              code: "DUPLICATE_CNIC_DETECTED",
              details: {
                maskedCnic: cnicNormalized.masked,
                recommendedAction: "SIGN_IN_OR_CONTACT_SUPPORT",
              },
            }
          );
        }

        const [existingSelfVerif] = await tx
          .select()
          .from(athleteVerifications)
          .where(eq(athleteVerifications.athleteId, params.userId))
          .limit(1);

        if (
          existingSelfVerif &&
          normalizeIdentityStatus(existingSelfVerif.status) === IdentityVerificationStatus.VERIFIED
        ) {
          throw new ConflictError("Your athlete identity is already verified.", {
            code: "IDENTITY_ALREADY_VERIFIED",
          });
        }

        // Mark any previous unpurged CNIC/selfie documents for this user as superseded
        const previousDocs = await tx
          .select()
          .from(athleteDocuments)
          .where(
            and(
              eq(athleteDocuments.athleteId, params.userId),
              eq(athleteDocuments.isDeleted, false)
            )
          );
        for (const prevDoc of previousDocs) {
          if (
            prevDoc.documentType === "CNIC_FRONT" ||
            prevDoc.documentType === "CNIC" ||
            prevDoc.documentType === "LIVE_SELFIE" ||
            prevDoc.documentType === "SELFIE"
          ) {
            await tx
              .update(athleteDocuments)
              .set({
                isDeleted: true,
                deletedAt: now,
                deletedReason: "SUPERSEDED_BY_RESUBMISSION",
                storagePurgedAt: now,
                updatedAt: now,
              })
              .where(eq(athleteDocuments.id, prevDoc.id));
            docsToPurgeAfterCommit.push({
              bucketName: prevDoc.bucketName,
              fileKey: prevDoc.fileKey,
            });
          }
        }

        // Store private document metadata rows
        const [cnicDoc] = await tx
          .insert(athleteDocuments)
          .values({
            athleteId: params.userId,
            documentType: "CNIC_FRONT",
            fileKey: cnicUpload.fileKey,
            bucketName: cnicUpload.bucketName,
            sha256Hash: cnicUpload.sha256Hash,
            mimeType: cnicUpload.mimeType,
            sizeBytes: cnicUpload.sizeBytes,
            retentionPolicy: "PURGE_ON_FINAL_DECISION",
            isDeleted: false,
          })
          .returning();

        const [selfieDoc] = await tx
          .insert(athleteDocuments)
          .values({
            athleteId: params.userId,
            documentType: "LIVE_SELFIE",
            fileKey: selfieUpload.fileKey,
            bucketName: selfieUpload.bucketName,
            sha256Hash: selfieUpload.sha256Hash,
            mimeType: selfieUpload.mimeType,
            sizeBytes: selfieUpload.sizeBytes,
            retentionPolicy: "PURGE_ON_FINAL_DECISION",
            isDeleted: false,
          })
          .returning();

        // Compare legal name against profile display name (flag discrepancy for Admin; NEVER overwrite profile!)
        const profileNameSnapshot = profile?.displayName || user.fullName;
        const nameDiscrepancyFlag =
          normalizeComparableName(legalName) !== normalizeComparableName(profileNameSnapshot);

        // Privacy-conscious duplicate-candidate signal: match normalized name + DOB across OTHER accounts
        // Explicitly NEVER auto-rejects because legitimate people can share the same name and DOB.
        const allVerifs = await tx.select().from(athleteVerifications);
        const targetNormName = normalizeComparableName(legalName);
        const targetDobIsoDate = dob.toISOString().slice(0, 10);
        const duplicateCandidateIds: string[] = [];
        for (const other of allVerifs) {
          if (other.athleteId === params.userId) continue;
          const otherDob = (other as any).submittedDateOfBirth
            ? new Date((other as any).submittedDateOfBirth).toISOString().slice(0, 10)
            : null;
          const otherName = normalizeComparableName((other as any).submittedFullName);
          if (otherDob && otherDob === targetDobIsoDate && otherName && otherName === targetNormName) {
            duplicateCandidateIds.push(other.athleteId);
          }
        }

        // Redacted OCR metadata (never store raw CNIC digits)
        const safeOcrMetadata = params.ocrExtracted
          ? {
              cnicNumberDetected: Boolean(params.ocrExtracted.cnicNumberDetected),
              fullNameDetected: params.ocrExtracted.fullNameDetected ?? null,
              dateOfBirthDetected: params.ocrExtracted.dateOfBirthDetected ?? null,
              manualFallbackUsed: Boolean(params.ocrExtracted.manualFallbackUsed),
            }
          : null;

        let savedVerification: any;
        if (existingSelfVerif) {
          const nextVersion = Number((existingSelfVerif as any).reviewVersion ?? 0) + 1;
          const [updated] = await tx
            .update(athleteVerifications)
            .set({
              status: IdentityVerificationStatus.PENDING_REVIEW,
              reviewerId: null,
              rejectionReason: null,
              cnicHash,
              cnicLast4,
              submittedFullName: legalName,
              submittedDateOfBirth: dob,
              profileNameSnapshot,
              nameDiscrepancyFlag,
              duplicateCandidateIds,
              cnicDocumentId: cnicDoc.id,
              selfieDocumentId: selfieDoc.id,
              ocrExtractedPayload: safeOcrMetadata,
              submittedAt: now,
              reviewedAt: null,
              resubmissionRequestedFields: [],
              imagesPurgedAt: null,
              imagesPurgeReason: null,
              privacyConsentAt: now,
              privacyPolicyVersion: PRIVACY_POLICY_VERSION,
              reviewVersion: nextVersion,
              updatedAt: now,
            })
            .where(eq(athleteVerifications.id, existingSelfVerif.id))
            .returning();
          savedVerification = updated;
        } else {
          const [inserted] = await tx
            .insert(athleteVerifications)
            .values({
              athleteId: params.userId,
              status: IdentityVerificationStatus.PENDING_REVIEW,
              cnicHash,
              cnicLast4,
              submittedFullName: legalName,
              submittedDateOfBirth: dob,
              profileNameSnapshot,
              nameDiscrepancyFlag,
              duplicateCandidateIds,
              cnicDocumentId: cnicDoc.id,
              selfieDocumentId: selfieDoc.id,
              ocrExtractedPayload: safeOcrMetadata,
              submittedAt: now,
              resubmissionRequestedFields: [],
              privacyConsentAt: now,
              privacyPolicyVersion: PRIVACY_POLICY_VERSION,
              reviewVersion: 1,
            })
            .returning();
          savedVerification = inserted;
        }

        await tx.insert(auditLogs).values({
          userId: params.userId,
          action: "IDENTITY_VERIFICATION_SUBMITTED",
          details: {
            verificationId: savedVerification.id,
            maskedCnic: cnicNormalized.masked,
            nameDiscrepancyFlag,
            duplicateCandidatesFlagged: duplicateCandidateIds.length,
            privacyPolicyVersion: PRIVACY_POLICY_VERSION,
          },
          ipAddress: params.ipAddress,
          userAgent: params.userAgent,
        });

        return {
          submissionId: savedVerification.id,
          identityVerificationStatus: IdentityVerificationStatus.PENDING_REVIEW,
          maskedCnic: cnicNormalized.masked,
          submittedFullName: legalName,
          submittedDateOfBirth: dob.toISOString(),
          nameDiscrepancyFlag,
          duplicateCandidatesFlagged: duplicateCandidateIds.length,
          submittedAt: now.toISOString(),
        };
      });

      // Clean up superseded private storage objects after DB transaction commits
      for (const oldDoc of docsToPurgeAfterCommit) {
        await StorageService.deletePrivateObject(oldDoc.bucketName, oldDoc.fileKey).catch((err) => {
          logger.warn({ err }, "Failed to delete superseded private document object");
        });
      }

      try {
        await auditLedgerService.logEvent({
          actorId: params.userId,
          entityType: "ATHLETE_IDENTITY_VERIFICATION",
          entityId: result.submissionId,
          action: "IDENTITY_VERIFICATION_SUBMITTED",
          payload: {
            maskedCnic: result.maskedCnic,
            nameDiscrepancyFlag: result.nameDiscrepancyFlag,
            duplicateCandidatesFlagged: result.duplicateCandidatesFlagged,
          },
        });
      } catch (err) {
        logger.warn({ err }, "Immutable audit ledger skipped for identity submission");
      }

      return result;
    } catch (err: any) {
      // Rollback uploaded private objects whenever submission fails or conflicts
      await Promise.allSettled([
        StorageService.deletePrivateObject(cnicUpload.bucketName, cnicUpload.fileKey),
        StorageService.deletePrivateObject(selfieUpload.bucketName, selfieUpload.fileKey),
      ]);
      // Map Postgres unique violation (23505) on active CNIC index cleanly to ConflictError
      if (rootDbError(err)?.code === "23505") {
        throw new ConflictError(
          "This CNIC is already linked to another active or verified ArmSphere account.",
          { code: "DUPLICATE_CNIC_DETECTED" }
        );
      }
      throw err;
    } finally {
      activeCnicSubmissionLocks.delete(cnicHash);
    }
  }

  // =========================================================================
  // ADMIN IDENTITY REVIEW QUEUE & AUTHORIZED PRIVATE DOCUMENT ACCESS
  // =========================================================================

  private static async assertAuthorizedReviewer(
    actorUserId: string,
    actorRole: string,
    targetProvince?: string | null,
    options?: { allowCollection?: boolean }
  ) {
    const normalizedRole = actorRole.trim().toUpperCase() as UserRole;
    if (!AUTHORIZED_IDENTITY_REVIEW_ROLES.includes(normalizedRole)) {
      throw new ForbiddenError(
        "Only authorized ArmSphere administrators or compliance officers can access identity review records.",
        { code: "ADMIN_REVIEW_FORBIDDEN" }
      );
    }

    const [reviewer] = await db
      .select()
      .from(users)
      .where(eq(users.id, actorUserId))
      .limit(1);
    if (!reviewer || !reviewer.isActive) {
      throw new ForbiddenError("Authorized reviewer account is not active.");
    }

    if (normalizedRole === UserRole.PROVINCIAL_DIRECTOR && !options?.allowCollection) {
      const normalizedTarget = (targetProvince ?? "").toString().trim().toUpperCase();
      if (!normalizedTarget) {
        throw new ForbiddenError(
          "Submissions without an assigned province may only be reviewed by national administrators.",
          { code: "PROVINCIAL_JURISDICTION_DENIED" }
        );
      }
      const reviewerProvince = (
        (reviewer as any).regionalCoverage ||
        (reviewer as any).province ||
        ""
      )
        .toString()
        .trim()
        .toUpperCase();
      if (!reviewerProvince || reviewerProvince !== normalizedTarget) {
        throw new ForbiddenError(
          "Provincial Directors may only inspect or review identity submissions within their assigned province.",
          { code: "PROVINCIAL_JURISDICTION_DENIED" }
        );
      }
    }

    return reviewer;
  }

  static async listAdminReviewQueue(params: {
    actorUserId: string;
    actorRole: string;
    status?: string;
    search?: string;
  }) {
    const reviewer = await this.assertAuthorizedReviewer(
      params.actorUserId,
      params.actorRole,
      undefined,
      { allowCollection: true }
    );
    const isProvincial =
      params.actorRole.trim().toUpperCase() === UserRole.PROVINCIAL_DIRECTOR;
    const reviewerProvince = (
      (reviewer as any).regionalCoverage ||
      (reviewer as any).province ||
      ""
    )
      .toString()
      .trim()
      .toUpperCase();

    const [verifs, allUsers, allProfiles, allDocs] = await Promise.all([
      db.select().from(athleteVerifications),
      db.select().from(users),
      db.select().from(athleteProfiles),
      db.select().from(athleteDocuments),
    ]);

    const now = new Date();
    let items = verifs
      .filter((v) => {
        // Show submissions that have actually entered the identity review workflow (or match explicit status filter)
        const norm = normalizeIdentityStatus(v.status);
        if (params.status && params.status.toUpperCase() !== "ALL") {
          const want = normalizeIdentityStatus(params.status);
          return norm === want;
        }
        return (
          norm === IdentityVerificationStatus.PENDING_REVIEW ||
          norm === IdentityVerificationStatus.NEEDS_RESUBMISSION ||
          norm === IdentityVerificationStatus.REJECTED ||
          norm === IdentityVerificationStatus.VERIFIED
        );
      })
      .map((v) => {
        const user = allUsers.find((u) => u.id === v.athleteId);
        const profile = allProfiles.find((p) => p.userId === v.athleteId);
        const cnicDoc = allDocs.find((d) => d.id === (v as any).cnicDocumentId);
        const selfieDoc = allDocs.find((d) => d.id === (v as any).selfieDocumentId);
        // Strictly resolve the active face video from this verification record's
        // linked document pointer so a historical video never hijacks a CNIC review.
        const faceVideoDoc =
          selfieDoc && selfieDoc.documentType === FACE_VIDEO_DOC_TYPE ? selfieDoc : undefined;
        const dob = (v as any).submittedDateOfBirth
          ? new Date((v as any).submittedDateOfBirth)
          : profile?.dateOfBirth
          ? new Date(profile.dateOfBirth)
          : null;
        const faceVideoFilename = faceVideoDoc
          ? faceVideoDoc.fileKey.split("/").pop() ?? faceVideoDoc.fileKey
          : null;

        return {
          submissionId: v.id,
          athleteUserId: v.athleteId,
          athleteProfileId: profile?.id ?? null,
          applicantDisplayName: profile?.displayName ?? user?.fullName ?? "Athlete",
          applicantEmail: user?.email ?? null,
          province: profile?.province ?? (user as any)?.province ?? null,
          city: profile?.city ?? null,
          weightClass: profile?.weightClass ?? null,
          verificationMethod: faceVideoDoc ? "FACE_VIDEO" : "CNIC_AND_SELFIE",
          phoneVerificationStatus: normalizePhoneStatus((user as any)?.phoneVerificationStatus),
          maskedPhoneNumber: maskPhoneE164((user as any)?.phoneNumberE164),
          identityVerificationStatus: normalizeIdentityStatus(v.status),
          maskedCnic: formatMaskedCnicFromLast4((v as any).cnicLast4),
          submittedFullName: (v as any).submittedFullName ?? null,
          profileNameSnapshot: (v as any).profileNameSnapshot ?? profile?.displayName ?? null,
          nameDiscrepancyFlag: Boolean((v as any).nameDiscrepancyFlag),
          submittedDateOfBirth: dob ? dob.toISOString() : null,
          currentAgeYears: dob ? calculateAgeOnDate(dob, now) : null,
          duplicateCandidateIds: Array.isArray((v as any).duplicateCandidateIds)
            ? (v as any).duplicateCandidateIds
            : [],
          hasCnicImage: Boolean(cnicDoc && !cnicDoc.isDeleted),
          hasSelfieImage: Boolean(selfieDoc && !selfieDoc.isDeleted && selfieDoc.documentType !== FACE_VIDEO_DOC_TYPE),
          hasFaceVideo: Boolean(faceVideoDoc && !faceVideoDoc.isDeleted),
          faceVideoDocumentId: faceVideoDoc?.id ?? null,
          faceVideoFilename,
          faceVideoSizeBytes: faceVideoDoc?.sizeBytes ?? null,
          faceVideoPurged: Boolean(faceVideoDoc?.isDeleted || faceVideoDoc?.storagePurgedAt),
          imagesPurgedAt: (v as any).imagesPurgedAt ?? null,
          submittedAt: (v as any).submittedAt ?? v.createdAt,
          reviewedAt: (v as any).reviewedAt ?? null,
          reviewerId: v.reviewerId ?? null,
          rejectionReason: v.rejectionReason ?? null,
          resubmissionRequestedFields: Array.isArray((v as any).resubmissionRequestedFields)
            ? (v as any).resubmissionRequestedFields
            : [],
          reviewVersion: Number((v as any).reviewVersion ?? 0),
        };
      });

    if (isProvincial) {
      items = items.filter((item) => {
        const p = (item.province || "").toString().trim().toUpperCase();
        return Boolean(reviewerProvince) && Boolean(p) && p === reviewerProvince;
      });
    }

    if (params.search && params.search.trim().length > 0) {
      const q = params.search.trim().toLowerCase();
      items = items.filter(
        (item) =>
          (item.applicantDisplayName || "").toLowerCase().includes(q) ||
          (item.submittedFullName || "").toLowerCase().includes(q) ||
          (item.maskedCnic || "").toLowerCase().includes(q) ||
          (item.city || "").toLowerCase().includes(q) ||
          (item.province || "").toLowerCase().includes(q)
      );
    }

    // Prioritize PENDING_REVIEW oldest-first so admins review queue fairly
    items.sort((a, b) => {
      const aPending = a.identityVerificationStatus === IdentityVerificationStatus.PENDING_REVIEW ? 0 : 1;
      const bPending = b.identityVerificationStatus === IdentityVerificationStatus.PENDING_REVIEW ? 0 : 1;
      if (aPending !== bPending) return aPending - bPending;
      return new Date(b.submittedAt).getTime() - new Date(a.submittedAt).getTime();
    });

    return items;
  }

  /**
   * Returns a single submission with short-lived (120s) authorized signed URLs
   * for the private CNIC front image and live selfie image.
   */
  static async getSubmissionDetailForAdmin(params: {
    submissionId: string;
    actorUserId: string;
    actorRole: string;
    ipAddress?: string;
    userAgent?: string;
  }) {
    const [verif] = await db
      .select()
      .from(athleteVerifications)
      .where(eq(athleteVerifications.id, params.submissionId))
      .limit(1);

    if (!verif) {
      throw new NotFoundError("Identity verification submission not found.");
    }

    const [profile] = await db
      .select()
      .from(athleteProfiles)
      .where(eq(athleteProfiles.userId, verif.athleteId))
      .limit(1);

    await this.assertAuthorizedReviewer(
      params.actorUserId,
      params.actorRole,
      profile?.province ?? null
    );

    const [user] = await db
      .select()
      .from(users)
      .where(eq(users.id, verif.athleteId))
      .limit(1);

    const docs = await db
      .select()
      .from(athleteDocuments)
      .where(eq(athleteDocuments.athleteId, verif.athleteId));

    const cnicDoc = docs.find((d) => d.id === (verif as any).cnicDocumentId && !d.isDeleted);
    const linkedSelfieRow = docs.find((d) => d.id === (verif as any).selfieDocumentId);
    const selfieDoc =
      linkedSelfieRow &&
      !linkedSelfieRow.isDeleted &&
      linkedSelfieRow.documentType !== FACE_VIDEO_DOC_TYPE
        ? linkedSelfieRow
        : undefined;
    const faceVideoDoc =
      linkedSelfieRow && linkedSelfieRow.documentType === FACE_VIDEO_DOC_TYPE
        ? linkedSelfieRow
        : undefined;

    const cnicImageAccess = cnicDoc
      ? await StorageService.generateShortLivedIdentityImageUrl(
          cnicDoc.bucketName,
          cnicDoc.fileKey,
          120
        )
      : null;
    const selfieImageAccess = selfieDoc
      ? await StorageService.generateShortLivedIdentityImageUrl(
          selfieDoc.bucketName,
          selfieDoc.fileKey,
          120
        )
      : null;
    const faceVideoFilename = faceVideoDoc
      ? faceVideoDoc.fileKey.split("/").pop() ?? faceVideoDoc.fileKey
      : null;
    const faceVideoAccess =
      faceVideoDoc && !faceVideoDoc.isDeleted
        ? await StorageService.generateShortLivedFaceVideoUrl(
            faceVideoDoc.bucketName,
            faceVideoDoc.fileKey,
            faceVideoFilename ?? undefined,
            120
          )
        : null;

    await db.insert(auditLogs).values({
      userId: params.actorUserId,
      action: "IDENTITY_DOCUMENTS_ACCESSED_BY_ADMIN",
      details: {
        submissionId: verif.id,
        athleteUserId: verif.athleteId,
        cnicSignedIssued: Boolean(cnicImageAccess),
        selfieSignedIssued: Boolean(selfieImageAccess),
        faceVideoSignedIssued: Boolean(faceVideoAccess),
      },
      ipAddress: params.ipAddress,
      userAgent: params.userAgent,
    });

    const dob = (verif as any).submittedDateOfBirth
      ? new Date((verif as any).submittedDateOfBirth)
      : profile?.dateOfBirth
      ? new Date(profile.dateOfBirth)
      : null;

    return {
      submissionId: verif.id,
      athleteUserId: verif.athleteId,
      athleteProfileId: profile?.id ?? null,
      applicantDisplayName: profile?.displayName ?? user?.fullName ?? "Athlete",
      applicantEmail: user?.email ?? null,
      province: profile?.province ?? null,
      city: profile?.city ?? null,
      weightClass: profile?.weightClass ?? null,
      verificationMethod: faceVideoDoc ? "FACE_VIDEO" : "CNIC_AND_SELFIE",
      phoneVerificationStatus: normalizePhoneStatus((user as any)?.phoneVerificationStatus),
      maskedPhoneNumber: maskPhoneE164((user as any)?.phoneNumberE164),
      identityVerificationStatus: normalizeIdentityStatus(verif.status),
      maskedCnic: formatMaskedCnicFromLast4((verif as any).cnicLast4),
      submittedFullName: (verif as any).submittedFullName ?? null,
      profileNameSnapshot: (verif as any).profileNameSnapshot ?? profile?.displayName ?? null,
      nameDiscrepancyFlag: Boolean((verif as any).nameDiscrepancyFlag),
      submittedDateOfBirth: dob ? dob.toISOString() : null,
      currentAgeYears: dob ? calculateAgeOnDate(dob, new Date()) : null,
      duplicateCandidateIds: Array.isArray((verif as any).duplicateCandidateIds)
        ? (verif as any).duplicateCandidateIds
        : [],
      ocrExtractedPayload: (verif as any).ocrExtractedPayload ?? null,
      cnicImage: cnicImageAccess,
      selfieImage: selfieImageAccess,
      faceVideo: faceVideoAccess
        ? {
            ...faceVideoAccess,
            filename: faceVideoFilename,
            mimeType: faceVideoDoc?.mimeType ?? "video/mp4",
            sizeBytes: faceVideoDoc?.sizeBytes ?? null,
          }
        : null,
      faceVideoFilename,
      faceVideoPurged: Boolean(faceVideoDoc?.isDeleted || faceVideoDoc?.storagePurgedAt),
      imagesPurgedAt: (verif as any).imagesPurgedAt ?? null,
      imagesPurgeReason: (verif as any).imagesPurgeReason ?? null,
      submittedAt: (verif as any).submittedAt ?? verif.createdAt,
      reviewedAt: (verif as any).reviewedAt ?? null,
      rejectionReason: verif.rejectionReason ?? null,
      resubmissionRequestedFields: Array.isArray((verif as any).resubmissionRequestedFields)
        ? (verif as any).resubmissionRequestedFields
        : [],
      reviewVersion: Number((verif as any).reviewVersion ?? 0),
    };
  }

  /**
   * Issues a short-lived signed image URL for a specific private identity document
   * ONLY for authorized administrators. Ordinary athletes and unauthorized roles receive 403.
   */
  static async getPrivateDocumentSignedUrl(params: {
    submissionId: string;
    kind: "CNIC_FRONT" | "LIVE_SELFIE" | "FACE_VIDEO";
    actorUserId: string;
    actorRole: string;
    ipAddress?: string;
    userAgent?: string;
  }) {
    const [verif] = await db
      .select()
      .from(athleteVerifications)
      .where(eq(athleteVerifications.id, params.submissionId))
      .limit(1);
    if (!verif) {
      throw new NotFoundError("Identity verification submission not found.");
    }

    const [profile] = await db
      .select()
      .from(athleteProfiles)
      .where(eq(athleteProfiles.userId, verif.athleteId))
      .limit(1);

    await this.assertAuthorizedReviewer(
      params.actorUserId,
      params.actorRole,
      profile?.province ?? null
    );

    let doc: any = null;
    if (params.kind === "FACE_VIDEO") {
      const linkedId = (verif as any).selfieDocumentId;
      if (!linkedId) {
        throw new NotFoundError("No face verification video is linked to this submission.");
      }
      const [found] = await db
        .select()
        .from(athleteDocuments)
        .where(
          and(
            eq(athleteDocuments.id, linkedId),
            eq(athleteDocuments.documentType, FACE_VIDEO_DOC_TYPE)
          )
        )
        .limit(1);
      doc = found ?? null;
    } else {
      const docId =
        params.kind === "CNIC_FRONT"
          ? (verif as any).cnicDocumentId
          : (verif as any).selfieDocumentId;

      if (!docId) {
        throw new NotFoundError("Requested identity photograph is no longer retained.");
      }

      const [found] = await db
        .select()
        .from(athleteDocuments)
        .where(eq(athleteDocuments.id, docId))
        .limit(1);
      doc = found ?? null;
    }

    if (!doc || doc.isDeleted) {
      throw new NotFoundError("Requested verification media has been deleted per retention policy.");
    }

    const filename = doc.fileKey.split("/").pop() ?? undefined;
    const access =
      params.kind === "FACE_VIDEO"
        ? await StorageService.generateShortLivedFaceVideoUrl(
            doc.bucketName,
            doc.fileKey,
            filename,
            120
          )
        : await StorageService.generateShortLivedIdentityImageUrl(
            doc.bucketName,
            doc.fileKey,
            120
          );

    await db.insert(auditLogs).values({
      userId: params.actorUserId,
      action: "IDENTITY_DOCUMENT_SIGNED_URL_ISSUED",
      details: {
        submissionId: verif.id,
        kind: params.kind,
        expiresInSeconds: access.expiresInSeconds,
      },
      ipAddress: params.ipAddress,
      userAgent: params.userAgent,
    });

    return access;
  }

  /**
   * Atomic, concurrency-safe Admin review action (APPROVE / REJECT / REQUEST_RESUBMISSION).
   * Enforces backend RBAC, provincial jurisdiction, prevents duplicate/concurrent decisions,
   * notifies the athlete, writes immutable audit logs, and triggers automatic deletion of
   * sensitive CNIC & selfie images from private storage according to retention policy.
   */
  static async reviewSubmission(params: {
    submissionId: string;
    actorUserId: string;
    actorRole: string;
    decision: IdentityReviewDecision;
    reason?: string;
    requestedFields?: string[];
    expectedReviewVersion?: number;
    overrideDecision?: boolean;
    ipAddress?: string;
    userAgent?: string;
  }) {
    const trimmedReason = params.reason?.trim() || "";
    const isOverride = params.overrideDecision === true;
    if (isOverride && params.actorRole.toUpperCase() !== UserRole.SYSTEM_ADMIN) {
      throw new ForbiddenError("Only System Administrator can override a finalized verification decision.", {
        code: "SYSTEM_ADMIN_REQUIRED",
      });
    }
    if (
      (isOverride ||
        params.decision === IdentityReviewDecision.REJECT ||
        params.decision === IdentityReviewDecision.REQUEST_RESUBMISSION) &&
      trimmedReason.length < 5
    ) {
      throw new BadRequestError(
        "A clear explanation (at least 5 characters) is required when rejecting, requesting resubmission, or overriding.",
        { code: "REVIEW_REASON_REQUIRED" }
      );
    }

    const [existingVerif] = await db
      .select()
      .from(athleteVerifications)
      .where(eq(athleteVerifications.id, params.submissionId))
      .limit(1);

    if (!existingVerif) {
      throw new NotFoundError("Identity verification submission not found.");
    }

    const [profile] = await db
      .select()
      .from(athleteProfiles)
      .where(eq(athleteProfiles.userId, existingVerif.athleteId))
      .limit(1);

    await this.assertAuthorizedReviewer(
      params.actorUserId,
      params.actorRole,
      profile?.province ?? null
    );

    const now = new Date();
    const storageObjectsToPurge: Array<{ bucketName: string; fileKey: string }> = [];

    const txResult = await db.transaction(async (tx) => {
      const [current] = await tx
        .select()
        .from(athleteVerifications)
        .where(eq(athleteVerifications.id, params.submissionId))
        .limit(1);

      if (!current) {
        throw new NotFoundError("Identity verification submission not found.");
      }

      const currentVersion = Number((current as any).reviewVersion ?? 0);
      if (
        params.expectedReviewVersion !== undefined &&
        params.expectedReviewVersion !== currentVersion
      ) {
        throw new ConflictError(
          "This submission was updated or reviewed by another administrator. Refresh the queue and try again.",
          { code: "CONCURRENT_REVIEW_CONFLICT" }
        );
      }

      const currentStatus = normalizeIdentityStatus(current.status);
      if (!isOverride && currentStatus !== IdentityVerificationStatus.PENDING_REVIEW) {
        throw new ConflictError(
          `Submission is already in status '${currentStatus}' and cannot be reviewed again until the athlete resubmits.`,
          {
            code: "DUPLICATE_OR_INVALID_REVIEW_DECISION",
            details: { currentStatus },
          }
        );
      }

      const targetStatus =
        params.decision === IdentityReviewDecision.APPROVE
          ? IdentityVerificationStatus.VERIFIED
          : params.decision === IdentityReviewDecision.REJECT
          ? IdentityVerificationStatus.REJECTED
          : IdentityVerificationStatus.NEEDS_RESUBMISSION;

      // Determine automatic image deletion policy:
      // - APPROVE: delete raw CNIC & selfie immediately after approval.
      // - REJECT: delete immediately when IDENTITY_DOC_RETENTION_HOURS_REJECTED == 0.
      // - REQUEST_RESUBMISSION: delete raw images immediately so fresh captures are required.
      const shouldPurgeNow =
        params.decision === IdentityReviewDecision.APPROVE ||
        params.decision === IdentityReviewDecision.REQUEST_RESUBMISSION ||
        (params.decision === IdentityReviewDecision.REJECT &&
          env.IDENTITY_DOC_RETENTION_HOURS_REJECTED === 0);

      const purgeReason =
        params.decision === IdentityReviewDecision.APPROVE
          ? "AUTO_PURGED_ON_APPROVAL"
          : params.decision === IdentityReviewDecision.REJECT
          ? "AUTO_PURGED_ON_REJECTION"
          : "AUTO_PURGED_ON_RESUBMISSION_REQUEST";

      if (shouldPurgeNow) {
        const docs = await tx
          .select()
          .from(athleteDocuments)
          .where(
            and(
              eq(athleteDocuments.athleteId, current.athleteId),
              eq(athleteDocuments.isDeleted, false)
            )
          );
        for (const doc of docs) {
          // Face verification videos are RETAINED until System Admin downloads
          // the backup ZIP manifest and confirms explicit cloud purge.
          if (doc.documentType === FACE_VIDEO_DOC_TYPE) {
            continue;
          }
          if (
            doc.id === (current as any).cnicDocumentId ||
            doc.id === (current as any).selfieDocumentId ||
            doc.documentType === "CNIC_FRONT" ||
            doc.documentType === "LIVE_SELFIE"
          ) {
            await tx
              .update(athleteDocuments)
              .set({
                isDeleted: true,
                deletedAt: now,
                deletedReason: purgeReason,
                storagePurgedAt: now,
                updatedAt: now,
              })
              .where(eq(athleteDocuments.id, doc.id));
            storageObjectsToPurge.push({
              bucketName: doc.bucketName,
              fileKey: doc.fileKey,
            });
          }
        }
      }

      const nextVersion = currentVersion + 1;
      const requestedFields =
        params.decision === IdentityReviewDecision.REQUEST_RESUBMISSION
          ? (params.requestedFields && params.requestedFields.length > 0
              ? params.requestedFields
              : ["CNIC_FRONT", "LIVE_SELFIE"])
          : [];

      const shouldRecordImagePurge = shouldPurgeNow && storageObjectsToPurge.length > 0;
      const [updated] = await tx
        .update(athleteVerifications)
        .set({
          status: targetStatus,
          reviewerId: params.actorUserId,
          reviewedAt: now,
          rejectionReason:
            params.decision === IdentityReviewDecision.APPROVE ? null : trimmedReason,
          resubmissionRequestedFields: requestedFields,
          imagesPurgedAt: shouldRecordImagePurge ? now : (current as any).imagesPurgedAt ?? null,
          imagesPurgeReason: shouldRecordImagePurge
            ? purgeReason
            : (current as any).imagesPurgedAt
            ? (current as any).imagesPurgeReason ?? null
            : null,
          reviewVersion: nextVersion,
          updatedAt: now,
        })
        .where(eq(athleteVerifications.id, current.id))
        .returning();

      // Notify the athlete clearly
      const notifTitle =
        params.decision === IdentityReviewDecision.APPROVE
          ? "Identity Verified — Official Events Unlocked"
          : params.decision === IdentityReviewDecision.REJECT
          ? "Identity Verification Rejected"
          : "Identity Resubmission Required";

      const notifMessage =
        params.decision === IdentityReviewDecision.APPROVE
          ? "An authorized ArmSphere administrator approved your identity verification. You can now apply to official tournaments and events."
          : params.decision === IdentityReviewDecision.REJECT
          ? `Your identity submission could not be approved: ${trimmedReason}. You may update your details and submit again.`
          : `An administrator requested updated identity documents: ${trimmedReason}. Please resubmit from your Athlete Passport.`;

      await tx.insert(notifications).values({
        userId: current.athleteId,
        category: "IDENTITY_VERIFICATION",
        priority: "HIGH",
        title: notifTitle,
        content: notifMessage,
        status: "UNREAD",
        metadata: {
          submissionId: current.id,
          decision: params.decision,
          identityVerificationStatus: targetStatus,
          resubmissionRequestedFields: requestedFields,
        },
      });

      await tx.insert(auditLogs).values({
        userId: params.actorUserId,
        action: `IDENTITY_VERIFICATION_${params.decision}`,
        details: {
          submissionId: current.id,
          athleteUserId: current.athleteId,
          previousStatus: currentStatus,
          nextStatus: targetStatus,
          reason: params.decision === IdentityReviewDecision.APPROVE ? null : trimmedReason,
          overrideDecision: isOverride,
          overrideReason: isOverride ? trimmedReason : null,
          imagesPurged: shouldPurgeNow,
          purgedCount: storageObjectsToPurge.length,
        },
        ipAddress: params.ipAddress,
        userAgent: params.userAgent,
      });

      return {
        submissionId: updated.id,
        athleteUserId: updated.athleteId,
        identityVerificationStatus: targetStatus,
        reviewerId: params.actorUserId,
        reviewedAt: now.toISOString(),
        rejectionReason: updated.rejectionReason ?? null,
        resubmissionRequestedFields: requestedFields,
        overrideDecision: isOverride,
        imagesPurged: shouldPurgeNow,
        purgedDocumentCount: storageObjectsToPurge.length,
        reviewVersion: nextVersion,
      };
    });

    // Execute object-storage deletion outside DB transaction so storage I/O never holds DB locks
    for (const obj of storageObjectsToPurge) {
      await StorageService.deletePrivateObject(obj.bucketName, obj.fileKey).catch((err) => {
        logger.error(
          { err, bucket: obj.bucketName },
          "Automatic post-decision private image deletion encountered an error"
        );
      });
    }

    try {
      await auditLedgerService.logEvent({
        actorId: params.actorUserId,
        entityType: "ATHLETE_IDENTITY_VERIFICATION",
        entityId: txResult.submissionId,
        action: `IDENTITY_VERIFICATION_${params.decision}`,
        payload: {
          athleteUserId: txResult.athleteUserId,
          status: txResult.identityVerificationStatus,
          overrideDecision: isOverride,
          ...(isOverride ? { overrideReason: trimmedReason } : {}),
          imagesPurged: txResult.imagesPurged,
        },
      });
    } catch (err) {
      logger.warn({ err }, "Immutable audit ledger skipped for identity review decision");
    }

    return txResult;
  }

  // =========================================================================
  // FACE-VIDEO VERIFICATION (Direct-to-B2 Presigned Upload + Backup/Purge)
  // =========================================================================

  private static signFaceVideoUploadToken(payload: {
    userId: string;
    documentId: string;
    fileKey: string;
    mimeType: string;
    sizeBytes: number;
    exp: number;
  }): string {
    const body = Buffer.from(JSON.stringify(payload)).toString("base64url");
    const sig = crypto
      .createHmac("sha256", env.JWT_ACCESS_SECRET)
      .update(`face-video-slot:${body}`)
      .digest("base64url");
    return `${body}.${sig}`;
  }

  private static verifyFaceVideoUploadToken(token: string, expected: {
    userId: string;
    documentId: string;
    fileKey: string;
    mimeType: string;
  }): boolean {
    const parts = token.split(".");
    if (parts.length !== 2) return false;
    const [body, sig] = parts;
    const expectedSig = crypto
      .createHmac("sha256", env.JWT_ACCESS_SECRET)
      .update(`face-video-slot:${body}`)
      .digest("base64url");
    const sigBuf = Buffer.from(sig);
    const expBuf = Buffer.from(expectedSig);
    if (sigBuf.length !== expBuf.length || !crypto.timingSafeEqual(sigBuf, expBuf)) {
      return false;
    }
    try {
      const parsed = JSON.parse(Buffer.from(body, "base64url").toString("utf8"));
      return (
        parsed.userId === expected.userId &&
        parsed.documentId === expected.documentId &&
        parsed.fileKey === expected.fileKey &&
        parsed.mimeType === expected.mimeType &&
        typeof parsed.exp === "number" &&
        Date.now() <= parsed.exp
      );
    } catch {
      return false;
    }
  }

  static async requestFaceVideoUploadSlot(params: {
    userId: string;
    mimeType: string;
    sizeBytes: number;
  }) {
    if (!isFaceVideoVerificationEnabled() || isCnicRequired()) {
      throw new BadRequestError(
        isCnicRequired()
          ? "CNIC verification is currently required. Face video alone cannot be submitted."
          : "Face video verification is currently disabled.",
        { code: isCnicRequired() ? "CNIC_REQUIRED_BY_POLICY" : "FACE_VIDEO_DISABLED" }
      );
    }
    const [user] = await db.select().from(users).where(eq(users.id, params.userId)).limit(1);
    if (!user || !user.isActive) {
      throw new NotFoundError("User account not found.");
    }
    const [profile] = await db
      .select()
      .from(athleteProfiles)
      .where(eq(athleteProfiles.userId, params.userId))
      .limit(1);

    const athleteName = (profile?.displayName || user.fullName || "athlete").toString();
    const slot = await StorageService.generatePresignedFaceVideoPostPolicy({
      athleteName,
      userId: user.id,
      mimeType: params.mimeType,
      sizeBytes: params.sizeBytes,
    });
    const uploadToken = this.signFaceVideoUploadToken({
      userId: user.id,
      documentId: slot.documentId,
      fileKey: slot.fileKey,
      mimeType: params.mimeType.trim().toLowerCase(),
      sizeBytes: Math.round(params.sizeBytes),
      exp: Date.now() + slot.expiresInSeconds * 1000,
    });
    return {
      ...slot,
      uploadToken,
    };
  }

  static async submitFaceVideoVerification(params: {
    userId: string;
    documentId: string;
    fileKey: string;
    mimeType: string;
    sizeBytes: number;
    uploadToken?: string;
    sha256Hash?: string;
    privacyConsentAccepted: boolean;
    ipAddress?: string;
    userAgent?: string;
  }) {
    if (!isFaceVideoVerificationEnabled() || isCnicRequired()) {
      throw new BadRequestError(
        isCnicRequired()
          ? "CNIC verification is currently required. Face video alone cannot bypass CNIC."
          : "Face video verification is currently disabled.",
        { code: isCnicRequired() ? "CNIC_REQUIRED_BY_POLICY" : "FACE_VIDEO_DISABLED" }
      );
    }
    if (!params.privacyConsentAccepted) {
      throw new BadRequestError(
        "Please accept the face-video verification privacy notice before submitting.",
        { code: "PRIVACY_CONSENT_REQUIRED" }
      );
    }

    const [user] = await db.select().from(users).where(eq(users.id, params.userId)).limit(1);
    if (!user || !user.isActive) {
      throw new NotFoundError("User account not found.");
    }
    const [profile] = await db
      .select()
      .from(athleteProfiles)
      .where(eq(athleteProfiles.userId, params.userId))
      .limit(1);

    const userShort = params.userId.replace(/[^a-zA-Z0-9]/g, "").toLowerCase().slice(0, 8) || "user";
    const expectedUploadPrefix = `private/verification/face-video-uploads/${userShort}/`;
    if (
      !params.fileKey.startsWith(expectedUploadPrefix) ||
      params.fileKey.includes("..") ||
      params.fileKey.includes("\\")
    ) {
      throw new BadRequestError("Invalid face video upload key for this account.", {
        code: "INVALID_FACE_VIDEO_KEY",
      });
    }

    const normalizedMime = params.mimeType.trim().toLowerCase();
    if (normalizedMime !== "video/mp4" && normalizedMime !== "video/quicktime") {
      throw new BadRequestError("Face verification video must be MP4 or MOV format.", {
        code: "INVALID_FACE_VIDEO_MIME",
      });
    }
    if (!Number.isFinite(params.sizeBytes) || params.sizeBytes <= 0 || params.sizeBytes > 25 * 1024 * 1024) {
      throw new BadRequestError("Face verification video size must be between 1 byte and 25 MB.", {
        code: "INVALID_FACE_VIDEO_SIZE",
      });
    }

    // Verify server-issued upload slot token AND confirm object actually exists in private storage.
    if (
      !params.uploadToken ||
      !this.verifyFaceVideoUploadToken(params.uploadToken, {
        userId: params.userId,
        documentId: params.documentId,
        fileKey: params.fileKey,
        mimeType: normalizedMime,
      })
    ) {
      throw new BadRequestError("Invalid or expired face video upload slot token.", {
        code: "INVALID_UPLOAD_SLOT_TOKEN",
      });
    }

    // Idempotency & race guard: if this documentId was already committed, never
    // overwrite or delete the committed final recording.
    const [existingDoc] = await db
      .select()
      .from(athleteDocuments)
      .where(eq(athleteDocuments.id, params.documentId))
      .limit(1);
    if (existingDoc) {
      if (existingDoc.athleteId !== params.userId) {
        throw new BadRequestError("Invalid face video document identifier.", {
          code: "INVALID_FACE_VIDEO_KEY",
        });
      }
      const [existingVerif] = await db
        .select()
        .from(athleteVerifications)
        .where(eq(athleteVerifications.athleteId, params.userId))
        .limit(1);
      return {
        submissionId: existingVerif?.id ?? existingDoc.id,
        status: normalizeIdentityStatus(existingVerif?.status),
        filename: existingDoc.fileKey.split("/").pop() ?? existingDoc.fileKey,
        submittedAt: new Date(existingDoc.createdAt).toISOString(),
        alreadySubmitted: true,
      };
    }

    const head = await StorageService.headPrivateObject(
      env.B2_BUCKET_COMPLIANCE_DOCS,
      params.fileKey
    );
    if (!head.exists) {
      throw new BadRequestError(
        "Uploaded video was not found in private storage. Please re-record and upload again.",
        { code: "FACE_VIDEO_UPLOAD_MISSING" }
      );
    }
    if (head.contentLength !== null && (head.contentLength <= 0 || head.contentLength > 25 * 1024 * 1024)) {
      throw new BadRequestError("Uploaded face video has an invalid size.", {
        code: "INVALID_FACE_VIDEO_SIZE",
      });
    }
    const verifiedSizeBytes = head.contentLength ?? Math.round(params.sizeBytes);
    const filenameOnly = params.fileKey.split("/").pop() ?? `${params.documentId}.mp4`;
    const immutableFinalKey = `private/verification/face-video/${userShort}/${filenameOnly}`;

    // Pre-check already-verified state before promoting the staging object.
    const [preExisting] = await db
      .select()
      .from(athleteVerifications)
      .where(eq(athleteVerifications.athleteId, params.userId))
      .limit(1);
    if (
      preExisting &&
      normalizeIdentityStatus(preExisting.status) === IdentityVerificationStatus.VERIFIED
    ) {
      throw new ConflictError("Your athlete profile is already verified.", {
        code: "ALREADY_VERIFIED",
      });
    }

    // Promote from writable upload staging key to an immutable final key so the
    // issued presigned PUT URL can never overwrite the reviewed recording.
    // Keep the staging key intact until the DB transaction commits so retries remain possible.
    await StorageService.copyPrivateObject(
      env.B2_BUCKET_COMPLIANCE_DOCS,
      params.fileKey,
      immutableFinalKey
    );

    const now = new Date();
    const safeHash =
      params.sha256Hash && /^[a-f0-9]{64}$/i.test(params.sha256Hash)
        ? params.sha256Hash.toLowerCase()
        : crypto.createHash("sha256").update(`${params.userId}:${immutableFinalKey}:${verifiedSizeBytes}`).digest("hex");

    let result: any;
    try {
      result = await db.transaction(async (tx) => {
      const [existing] = await tx
        .select()
        .from(athleteVerifications)
        .where(eq(athleteVerifications.athleteId, params.userId))
        .limit(1);

      if (existing && normalizeIdentityStatus(existing.status) === IdentityVerificationStatus.VERIFIED) {
        throw new ConflictError("Your athlete profile is already verified.", {
          code: "ALREADY_VERIFIED",
        });
      }

      const [doc] = await tx
        .insert(athleteDocuments)
        .values({
          id: params.documentId,
          athleteId: params.userId,
          documentType: FACE_VIDEO_DOC_TYPE,
          fileKey: immutableFinalKey,
          bucketName: env.B2_BUCKET_COMPLIANCE_DOCS,
          sha256Hash: safeHash,
          mimeType: normalizedMime,
          sizeBytes: verifiedSizeBytes,
          retentionPolicy: FACE_VIDEO_RETENTION_POLICY,
          isDeleted: false,
          createdAt: now,
          updatedAt: now,
        })
        .returning();

      const displayName = (profile?.displayName || user.fullName || "Athlete").toString();
      let saved: any;
      if (existing) {
        const nextVersion = Number((existing as any).reviewVersion ?? 0) + 1;
        const [updated] = await tx
          .update(athleteVerifications)
          .set({
            status: IdentityVerificationStatus.PENDING_REVIEW,
            selfieDocumentId: doc.id,
            submittedFullName: displayName,
            profileNameSnapshot: displayName,
            rejectionReason: null,
            resubmissionRequestedFields: [],
            submittedAt: now,
            reviewedAt: null,
            reviewerId: null,
            privacyConsentAt: now,
            privacyPolicyVersion: PRIVACY_POLICY_VERSION,
            reviewVersion: nextVersion,
            updatedAt: now,
          })
          .where(eq(athleteVerifications.id, existing.id))
          .returning();
        saved = updated;
      } else {
        const [created] = await tx
          .insert(athleteVerifications)
          .values({
            athleteId: params.userId,
            status: IdentityVerificationStatus.PENDING_REVIEW,
            selfieDocumentId: doc.id,
            submittedFullName: displayName,
            profileNameSnapshot: displayName,
            nameDiscrepancyFlag: false,
            submittedAt: now,
            privacyConsentAt: now,
            privacyPolicyVersion: PRIVACY_POLICY_VERSION,
            reviewVersion: 1,
            createdAt: now,
            updatedAt: now,
          })
          .returning();
        saved = created;
      }

      await tx.insert(auditLogs).values({
        userId: params.userId,
        action: "FACE_VIDEO_VERIFICATION_SUBMITTED",
        details: {
          submissionId: saved.id,
          documentId: doc.id,
          filename: params.fileKey.split("/").pop(),
          sizeBytes: Math.round(params.sizeBytes),
          mimeType: normalizedMime,
        },
        ipAddress: params.ipAddress,
        userAgent: params.userAgent,
      });

        return saved;
      });
    } catch (err) {
      // Remove the uncommitted final copy ONLY if no committed DB row references it,
      // so a concurrent retry failure can never erase an already-committed recording.
      try {
        const [committed] = await db
          .select({ id: athleteDocuments.id })
          .from(athleteDocuments)
          .where(eq(athleteDocuments.fileKey, immutableFinalKey))
          .limit(1);
        if (!committed) {
          await StorageService.deletePrivateObjectAllVersions(
            env.B2_BUCKET_COMPLIANCE_DOCS,
            immutableFinalKey
          );
        }
      } catch (cleanupErr) {
        logger.warn({ cleanupErr }, "Skipped/failed uncommitted final face-video cleanup");
      }
      throw err;
    }

    // DB transaction committed safely — now remove the writable staging upload object.
    await StorageService.deletePrivateObjectAllVersions(
      env.B2_BUCKET_COMPLIANCE_DOCS,
      params.fileKey
    ).catch((err) => {
      logger.warn({ err }, "Could not immediately clean up face-video upload staging key");
    });

    return {
      submissionId: result.id,
      status: IdentityVerificationStatus.PENDING_REVIEW,
      filename: immutableFinalKey.split("/").pop() ?? immutableFinalKey,
      submittedAt: now.toISOString(),
    };
  }

  /**
   * SYSTEM_ADMIN-only export manifest for backing up approved, unpurged face
   * verification videos directly from Backblaze B2 (zero Vercel 4.5 MB limit).
   */
  static async listApprovedFaceVideosForBackup(params: {
    actorUserId: string;
    actorRole: string;
  }) {
    if (params.actorRole.toUpperCase() !== UserRole.SYSTEM_ADMIN) {
      throw new ForbiddenError("Only System Administrator can export approved verification videos.", {
        code: "SYSTEM_ADMIN_REQUIRED",
      });
    }

    const verifs = await db
      .select()
      .from(athleteVerifications)
      .where(eq(athleteVerifications.status, IdentityVerificationStatus.VERIFIED));

    const docs = await db
      .select()
      .from(athleteDocuments)
      .where(
        and(
          eq(athleteDocuments.documentType, FACE_VIDEO_DOC_TYPE),
          eq(athleteDocuments.isDeleted, false)
        )
      );

    const allUsers = await db.select().from(users);
    const allProfiles = await db.select().from(athleteProfiles);

    const items: Array<{
      submissionId: string;
      documentId: string;
      athleteUserId: string;
      athleteName: string;
      province: string | null;
      verifiedAt: string | null;
      recommendedFilename: string;
      mimeType: string;
      sizeBytes: number;
      sha256Hash: string;
      downloadUrl: string;
      expiresAt: string;
    }> = [];

    let totalSizeBytes = 0;

    for (const v of verifs) {
      // Export ALL active, unpurged FACE_VIDEO documents for this verified athlete
      // so earlier resubmission clips are never silently orphaned or purged without backup.
      const athleteVideos = docs
        .filter((d) => d.athleteId === v.athleteId)
        .sort((a, b) => new Date(b.createdAt).getTime() - new Date(a.createdAt).getTime());
      if (!athleteVideos.length) continue;

      const user = allUsers.find((u) => u.id === v.athleteId);
      const profile = allProfiles.find((p) => p.userId === v.athleteId);
      for (const videoDoc of athleteVideos) {
        const recommendedFilename = (videoDoc.fileKey.split("/").pop() ?? `${videoDoc.id}.mp4`).replace(
          /[^a-zA-Z0-9._-]/g,
          "_"
        );
        const access = await StorageService.generateShortLivedFaceVideoUrl(
          videoDoc.bucketName,
          videoDoc.fileKey,
          recommendedFilename,
          600
        );
        const sizeBytes = Number(videoDoc.sizeBytes ?? 0);
        totalSizeBytes += sizeBytes;

        items.push({
          submissionId: v.id,
          documentId: videoDoc.id,
          athleteUserId: v.athleteId,
          athleteName: profile?.displayName ?? user?.fullName ?? "Athlete",
          province: profile?.province ?? null,
          verifiedAt: v.reviewedAt ? new Date(v.reviewedAt).toISOString() : null,
          recommendedFilename,
          mimeType: videoDoc.mimeType ?? "video/mp4",
          sizeBytes,
          sha256Hash: videoDoc.sha256Hash,
          downloadUrl: access.signedUrl,
          expiresAt: access.expiresAt,
        });
      }
    }

    const dateTag = new Date().toISOString().slice(0, 10);
    const scriptLines = [
      `$dest = "$env:USERPROFILE\\ArmSphere-Verified-Backup-${dateTag}"`,
      `New-Item -ItemType Directory -Force -Path $dest | Out-Null`,
      ...items.map((item) => {
        const escapedUrl = item.downloadUrl.replace(/[\r\n]/g, "").replace(/'/g, "''");
        return `Invoke-WebRequest -Uri '${escapedUrl}' -OutFile (Join-Path $dest '${item.recommendedFilename}')`;
      }),
      `Compress-Archive -Path "$dest\\*" -DestinationPath "$dest.zip" -Force`,
      `Write-Host "Saved ${items.length} verified videos to $dest.zip"`,
    ];

    await db.insert(auditLogs).values({
      userId: params.actorUserId,
      action: "ADMIN_FACE_VIDEO_BACKUP_MANIFEST_EXPORTED",
      details: {
        videoCount: items.length,
        totalSizeBytes,
      },
    });

    return {
      generatedAt: new Date().toISOString(),
      count: items.length,
      totalSizeBytes,
      items,
      powershellBackupScript: items.length > 0 ? scriptLines.join("\n") : "",
    };
  }

  /**
   * SYSTEM_ADMIN-only confirmed cloud purge for already-approved FACE_VIDEO files
   * after the admin has explicitly downloaded and verified their local ZIP backup.
   * Never revokes verified athlete badges or audit history.
   */
  static async purgeBackedUpFaceVideos(params: {
    actorUserId: string;
    actorRole: string;
    documentIds: string[];
    confirmDownloaded: boolean;
    ipAddress?: string;
    userAgent?: string;
  }) {
    if (params.actorRole.toUpperCase() !== UserRole.SYSTEM_ADMIN) {
      throw new ForbiddenError("Only System Administrator can purge backed-up verification videos.", {
        code: "SYSTEM_ADMIN_REQUIRED",
      });
    }
    if (!params.confirmDownloaded) {
      throw new BadRequestError(
        "Confirm that the backup ZIP has been downloaded and checked before purging cloud videos.",
        { code: "BACKUP_CONFIRMATION_REQUIRED" }
      );
    }
    const uniqueDocIds = Array.from(new Set(params.documentIds.filter(Boolean)));
    if (!uniqueDocIds.length) {
      throw new BadRequestError("Select at least one backed-up video document to purge.", {
        code: "NO_DOCUMENTS_SELECTED",
      });
    }

    const now = new Date();
    const candidates: Array<{ doc: any; verif: any }> = [];

    for (const docId of uniqueDocIds) {
      const [doc] = await db
        .select()
        .from(athleteDocuments)
        .where(
          and(
            eq(athleteDocuments.id, docId),
            eq(athleteDocuments.documentType, FACE_VIDEO_DOC_TYPE),
            eq(athleteDocuments.isDeleted, false)
          )
        )
        .limit(1);
      if (!doc) continue;

      const [verif] = await db
        .select()
        .from(athleteVerifications)
        .where(eq(athleteVerifications.athleteId, doc.athleteId))
        .limit(1);
      if (!verif || normalizeIdentityStatus(verif.status) !== IdentityVerificationStatus.VERIFIED) {
        continue;
      }
      candidates.push({ doc, verif });
    }

    const purgedDocumentIds: string[] = [];
    const failedDocumentIds: string[] = [];
    const touchedSubmissionIds = new Set<string>();

    // Perform version-aware permanent B2 deletion FIRST. Only mark rows deleted
    // in the database after Backblaze confirms removal so failures stay retryable.
    for (const { doc, verif } of candidates) {
      try {
        await StorageService.deletePrivateObjectAllVersions(doc.bucketName, doc.fileKey);
        await db
          .update(athleteDocuments)
          .set({
            isDeleted: true,
            deletedAt: now,
            deletedReason: "ADMIN_BACKED_UP_AND_PURGED",
            storagePurgedAt: now,
            updatedAt: now,
          })
          .where(eq(athleteDocuments.id, doc.id));
        purgedDocumentIds.push(doc.id);
        touchedSubmissionIds.add(verif.id);
      } catch (err) {
        failedDocumentIds.push(doc.id);
        logger.error(
          { err, documentId: doc.id, keyPrefix: doc.fileKey.split("/").slice(0, 3).join("/") },
          "Permanent version-aware face video purge failed; keeping document active for retry"
        );
      }
    }

    // Only set imagesPurgedAt on submissions that have zero remaining active face videos.
    const fullyPurgedSubmissionIds: string[] = [];
    for (const submissionId of touchedSubmissionIds) {
      const [verif] = await db
        .select()
        .from(athleteVerifications)
        .where(eq(athleteVerifications.id, submissionId))
        .limit(1);
      if (!verif) continue;

      const remaining = await db
        .select()
        .from(athleteDocuments)
        .where(
          and(
            eq(athleteDocuments.athleteId, verif.athleteId),
            eq(athleteDocuments.documentType, FACE_VIDEO_DOC_TYPE),
            eq(athleteDocuments.isDeleted, false)
          )
        );
      if (remaining.length === 0) {
        await db
          .update(athleteVerifications)
          .set({
            imagesPurgedAt: now,
            imagesPurgeReason: "ADMIN_BACKED_UP_AND_PURGED",
            updatedAt: now,
          })
          .where(eq(athleteVerifications.id, verif.id));
        fullyPurgedSubmissionIds.push(verif.id);
      }
    }

    await db.insert(auditLogs).values({
      userId: params.actorUserId,
      action: "ADMIN_FACE_VIDEOS_PURGED_AFTER_BACKUP",
      details: {
        purgedDocumentCount: purgedDocumentIds.length,
        failedDocumentCount: failedDocumentIds.length,
        purgedDocumentIds,
        failedDocumentIds,
        fullyPurgedSubmissionIds,
      },
      ipAddress: params.ipAddress,
      userAgent: params.userAgent,
    });

    return {
      purgedDocumentCount: purgedDocumentIds.length,
      failedDocumentCount: failedDocumentIds.length,
      purgedSubmissionCount: fullyPurgedSubmissionIds.length,
      purgedDocumentIds,
      failedDocumentIds,
      purgedSubmissionIds: fullyPurgedSubmissionIds,
      purgedAt: now.toISOString(),
    };
  }

  // =========================================================================
  // OFFICIAL EVENT & TOURNAMENT ELIGIBILITY GATE (BACKEND AUTHORITATIVE)
  // =========================================================================

  /**
   * Independent backend eligibility enforcement for official events, tournaments,
   * and championship challenges. Never trusts Flutter UI hiding alone.
   */
  static async assertOfficialEventEligibility(params: {
    tx?: any;
    athleteUserId: string;
    eventId?: string;
    eventStartDate?: Date | null;
    division?: string;
    eventStep1Config?: Record<string, any> | null;
  }) {
    const queryDb = params.tx || db;

    const [user] = await queryDb
      .select()
      .from(users)
      .where(eq(users.id, params.athleteUserId))
      .limit(1);

    if (!user) {
      throw new NotFoundError("Athlete user account not found.");
    }

    const [verification] = await queryDb
      .select()
      .from(athleteVerifications)
      .where(eq(athleteVerifications.athleteId, params.athleteUserId))
      .limit(1);

    const [profile] = await queryDb
      .select()
      .from(athleteProfiles)
      .where(eq(athleteProfiles.userId, params.athleteUserId))
      .limit(1);

    const phoneStatus = normalizePhoneStatus((user as any).phoneVerificationStatus);
    const identityStatus = normalizeIdentityStatus(verification?.status);

    if (isPhoneOtpRequired() && phoneStatus !== PhoneVerificationStatus.VERIFIED) {
      throw new ForbiddenError(
        "Verify your Pakistani WhatsApp number before applying to official events or tournaments.",
        {
          code: "PHONE_VERIFICATION_REQUIRED",
          details: {
            phoneVerificationStatus: phoneStatus,
            identityVerificationStatus: identityStatus,
            requiredStep: "VERIFY_PHONE",
            eventId: params.eventId ?? null,
          },
        }
      );
    }

    if (identityStatus !== IdentityVerificationStatus.VERIFIED) {
      const codeMap: Record<IdentityVerificationStatus, string> = {
        [IdentityVerificationStatus.UNVERIFIED]: "IDENTITY_VERIFICATION_REQUIRED",
        [IdentityVerificationStatus.PENDING_REVIEW]: "IDENTITY_PENDING_REVIEW",
        [IdentityVerificationStatus.REJECTED]: "IDENTITY_REJECTED",
        [IdentityVerificationStatus.NEEDS_RESUBMISSION]: "IDENTITY_NEEDS_RESUBMISSION",
        [IdentityVerificationStatus.VERIFIED]: "VERIFIED",
      };

      const messageMap: Record<IdentityVerificationStatus, string> = {
        [IdentityVerificationStatus.UNVERIFIED]: isCnicRequired()
          ? "Complete CNIC & live selfie identity verification before applying to official events or tournaments."
          : "Complete your quick live face video verification before applying to official events or tournaments.",
        [IdentityVerificationStatus.PENDING_REVIEW]:
          "Your identity verification is currently under Admin review. You can apply as soon as it is approved.",
        [IdentityVerificationStatus.REJECTED]:
          `Your identity verification was rejected${verification?.rejectionReason ? `: ${verification.rejectionReason}` : ""}. Please submit corrected documents to become eligible.`,
        [IdentityVerificationStatus.NEEDS_RESUBMISSION]:
          `Identity resubmission is required${verification?.rejectionReason ? `: ${verification.rejectionReason}` : ""}. Please resubmit to apply.`,
        [IdentityVerificationStatus.VERIFIED]: "",
      };

      const requiredStep =
        identityStatus === IdentityVerificationStatus.PENDING_REVIEW
          ? "WAIT_ADMIN_REVIEW"
          : identityStatus === IdentityVerificationStatus.UNVERIFIED
          ? "SUBMIT_IDENTITY"
          : "RESUBMIT_IDENTITY";

      throw new ForbiddenError(messageMap[identityStatus], {
        code: codeMap[identityStatus],
        details: {
          phoneVerificationStatus: phoneStatus,
          identityVerificationStatus: identityStatus,
          rejectionReason: verification?.rejectionReason ?? null,
          resubmissionRequestedFields: Array.isArray((verification as any)?.resubmissionRequestedFields)
            ? (verification as any).resubmissionRequestedFields
            : [],
          requiredStep,
          eventId: params.eventId ?? null,
        },
      });
    }

    // Age eligibility check strictly from competition date + configured event rules (never hardcoded)
    if (params.eventStartDate) {
      const dobRaw = (verification as any)?.submittedDateOfBirth ?? profile?.dateOfBirth ?? null;
      const dob = dobRaw ? new Date(dobRaw) : null;
      const ageEval = evaluateEventAgeEligibility({
        dateOfBirth: dob && !Number.isNaN(dob.getTime()) ? dob : null,
        competitionDate: new Date(params.eventStartDate),
        division: params.division,
        eventStep1Config: params.eventStep1Config ?? null,
      });
      if (!ageEval.eligible) {
        throw new ForbiddenError(
          ageEval.reason || "Athlete does not satisfy this event's age eligibility rules.",
          {
            code: "AGE_ELIGIBILITY_FAILED",
            details: {
              ageOnCompetitionDate: ageEval.ageOnCompetitionDate,
              appliedRule: ageEval.appliedRule,
              eventId: params.eventId ?? null,
            },
          }
        );
      }
    }

    return {
      phoneVerificationStatus: phoneStatus,
      identityVerificationStatus: identityStatus,
    };
  }

  /**
   * Read-only Tier 1 + Tier 2 verification eligibility check for Referee
   * certification applications, grants, and officiating gates.
   *
   * NOTE: Team/Club Wars and Peer 1v1 casual matches remain 100% open to
   * unverified athletes — never call this helper on those flows.
   */
  static async checkRefereeCertificationEligibility(
    athleteUserId: string,
    tx?: any
  ): Promise<{
    eligible: boolean;
    specificCode: string | null;
    message: string | null;
    requiredStep: string | null;
    phoneVerificationStatus: PhoneVerificationStatus;
    identityVerificationStatus: IdentityVerificationStatus;
  }> {
    const queryDb = tx || db;

    const [user] = await queryDb
      .select()
      .from(users)
      .where(eq(users.id, athleteUserId))
      .limit(1);

    if (!user) {
      throw new NotFoundError("Athlete user account not found.");
    }

    const [verification] = await queryDb
      .select()
      .from(athleteVerifications)
      .where(eq(athleteVerifications.athleteId, athleteUserId))
      .limit(1);

    const phoneStatus = normalizePhoneStatus((user as any).phoneVerificationStatus);
    const identityStatus = normalizeIdentityStatus(verification?.status);

    if (isPhoneOtpRequired() && phoneStatus !== PhoneVerificationStatus.VERIFIED) {
      return {
        eligible: false,
        specificCode: "PHONE_VERIFICATION_REQUIRED",
        message: "Complete phone verification (Tier 1) before applying for Referee certification or officiating.",
        requiredStep: "VERIFY_PHONE",
        phoneVerificationStatus: phoneStatus,
        identityVerificationStatus: identityStatus,
      };
    }

    if (identityStatus !== IdentityVerificationStatus.VERIFIED) {
      const codeMap: Record<IdentityVerificationStatus, string> = {
        [IdentityVerificationStatus.UNVERIFIED]: "IDENTITY_VERIFICATION_REQUIRED",
        [IdentityVerificationStatus.PENDING_REVIEW]: "IDENTITY_PENDING_REVIEW",
        [IdentityVerificationStatus.REJECTED]: "IDENTITY_REJECTED",
        [IdentityVerificationStatus.NEEDS_RESUBMISSION]: "IDENTITY_NEEDS_RESUBMISSION",
        [IdentityVerificationStatus.VERIFIED]: "VERIFIED",
      };
      const messageMap: Record<IdentityVerificationStatus, string> = {
        [IdentityVerificationStatus.UNVERIFIED]: isCnicRequired()
          ? "Complete CNIC & live selfie identity verification (Tier 2) before applying for Referee certification or officiating."
          : "Complete your quick live face video verification before applying for Referee certification or officiating.",
        [IdentityVerificationStatus.PENDING_REVIEW]:
          "Your identity verification is currently under Admin review. You can become a certified referee once approved.",
        [IdentityVerificationStatus.REJECTED]:
          `Your identity verification was rejected${verification?.rejectionReason ? `: ${verification.rejectionReason}` : ""}. Please resubmit to qualify for Referee certification.`,
        [IdentityVerificationStatus.NEEDS_RESUBMISSION]:
          `Identity resubmission is required${verification?.rejectionReason ? `: ${verification.rejectionReason}` : ""}. Please resubmit to qualify for Referee certification.`,
        [IdentityVerificationStatus.VERIFIED]: "",
      };
      const requiredStep =
        identityStatus === IdentityVerificationStatus.PENDING_REVIEW
          ? "WAIT_ADMIN_REVIEW"
          : identityStatus === IdentityVerificationStatus.UNVERIFIED
          ? "SUBMIT_IDENTITY"
          : "RESUBMIT_IDENTITY";

      return {
        eligible: false,
        specificCode: codeMap[identityStatus],
        message: messageMap[identityStatus],
        requiredStep,
        phoneVerificationStatus: phoneStatus,
        identityVerificationStatus: identityStatus,
      };
    }

    return {
      eligible: true,
      specificCode: null,
      message: null,
      requiredStep: null,
      phoneVerificationStatus: phoneStatus,
      identityVerificationStatus: identityStatus,
    };
  }

  /**
   * Authoritative backend gate for Referee certification applications, grants,
   * and official refereeing actions. Throws ForbiddenError with code
   * `VERIFICATION_REQUIRED` and `details.requiredStep`.
   */
  static async assertRefereeCertificationEligibility(params: {
    tx?: any;
    athleteUserId: string;
    contextLabel?: string;
  }) {
    const check = await this.checkRefereeCertificationEligibility(
      params.athleteUserId,
      params.tx
    );
    if (!check.eligible) {
      throw new ForbiddenError(
        check.message ||
          `Identity verification is required for ${params.contextLabel || "referee certification"}.`,
        {
          code: "VERIFICATION_REQUIRED",
          details: {
            gate: "VERIFICATION_REQUIRED",
            specificCode: check.specificCode,
            requiredStep: check.requiredStep,
            phoneVerificationStatus: check.phoneVerificationStatus,
            identityVerificationStatus: check.identityVerificationStatus,
            context: params.contextLabel ?? "referee_certification",
          },
        }
      );
    }
    return check;
  }
}

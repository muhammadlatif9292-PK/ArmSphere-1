import { and, desc, eq, inArray } from "drizzle-orm";
import { db } from "../config/db.js";
import {
  athleteProfiles,
  eventRegistrations,
  events,
  manualPaymentSubmissions,
  organizations,
  users,
} from "@armsphere/db-schema";
import {
  BadRequestError,
  ConflictError,
  ForbiddenError,
  NotFoundError,
  logger,
} from "@armsphere/core";
import { UserRole } from "@armsphere/types";
import { StorageService } from "./storage.js";
import { auditLedgerService } from "./auditLedger.js";
import { NotificationService } from "./notification.js";
import { IdentityVerificationService } from "./identityVerification.js";
import { TournamentService } from "./tournament.js";

export type PkrPaymentMethod =
  | "RAAST"
  | "EASYPAISA"
  | "JAZZCASH"
  | "BANK_IBFT"
  | "CASH_AT_VENUE";

export const PKR_ELECTRONIC_METHODS: ReadonlySet<PkrPaymentMethod> = new Set([
  "RAAST",
  "EASYPAISA",
  "JAZZCASH",
  "BANK_IBFT",
]);

export interface PkrPaymentConfig {
  raastId: string | null;
  easypaisaNumber: string | null;
  jazzcashNumber: string | null;
  bankName: string | null;
  bankIban: string | null;
  bankAccountTitle: string | null;
  paymentInstructions: string | null;
  allowCashAtVenue: boolean;
}

export interface EnabledPkrMethodDescriptor {
  method: PkrPaymentMethod;
  label: string;
  requiresReceipt: boolean;
  requiresReference: boolean;
  copyableFields: Array<{ label: string; value: string }>;
}

const cleanOptionalText = (val: unknown, maxLen: number): string | null => {
  if (typeof val !== "string") return null;
  const trimmed = val.trim();
  if (!trimmed) return null;
  return trimmed.slice(0, maxLen);
};

export function normalizePkrPaymentConfig(raw: unknown): PkrPaymentConfig {
  const src = raw && typeof raw === "object" ? (raw as Record<string, unknown>) : {};
  return {
    raastId: cleanOptionalText(src.raastId, 120),
    easypaisaNumber: cleanOptionalText(src.easypaisaNumber, 40),
    jazzcashNumber: cleanOptionalText(src.jazzcashNumber, 40),
    bankName: cleanOptionalText(src.bankName, 120),
    bankIban: cleanOptionalText(src.bankIban, 64),
    bankAccountTitle: cleanOptionalText(src.bankAccountTitle, 140),
    paymentInstructions: cleanOptionalText(src.paymentInstructions, 1000),
    allowCashAtVenue: src.allowCashAtVenue === true,
  };
}

export function mergePkrPaymentConfigs(
  orgRaw: unknown,
  eventRaw: unknown
): PkrPaymentConfig {
  const orgCfg = normalizePkrPaymentConfig(orgRaw);
  const eventSrc =
    eventRaw && typeof eventRaw === "object" ? (eventRaw as Record<string, unknown>) : null;
  if (!eventSrc) return orgCfg;
  const eventCfg = normalizePkrPaymentConfig(eventSrc);
  const hasExplicit = (k: string) => Object.prototype.hasOwnProperty.call(eventSrc, k);

  return {
    raastId: hasExplicit("raastId") ? eventCfg.raastId : orgCfg.raastId,
    easypaisaNumber: hasExplicit("easypaisaNumber")
      ? eventCfg.easypaisaNumber
      : orgCfg.easypaisaNumber,
    jazzcashNumber: hasExplicit("jazzcashNumber")
      ? eventCfg.jazzcashNumber
      : orgCfg.jazzcashNumber,
    bankName: hasExplicit("bankName") ? eventCfg.bankName : orgCfg.bankName,
    bankIban: hasExplicit("bankIban") ? eventCfg.bankIban : orgCfg.bankIban,
    bankAccountTitle: hasExplicit("bankAccountTitle")
      ? eventCfg.bankAccountTitle
      : orgCfg.bankAccountTitle,
    paymentInstructions: hasExplicit("paymentInstructions")
      ? eventCfg.paymentInstructions
      : orgCfg.paymentInstructions,
    allowCashAtVenue: hasExplicit("allowCashAtVenue")
      ? eventCfg.allowCashAtVenue
      : orgCfg.allowCashAtVenue,
  };
}

export function buildEnabledPkrMethods(config: PkrPaymentConfig): EnabledPkrMethodDescriptor[] {
  const methods: EnabledPkrMethodDescriptor[] = [];

  if (config.raastId) {
    methods.push({
      method: "RAAST",
      label: "Raast Transfer",
      requiresReceipt: true,
      requiresReference: true,
      copyableFields: [
        { label: "Raast ID", value: config.raastId },
        ...(config.bankAccountTitle
          ? [{ label: "Account Title", value: config.bankAccountTitle }]
          : []),
      ],
    });
  }

  if (config.easypaisaNumber) {
    methods.push({
      method: "EASYPAISA",
      label: "Easypaisa",
      requiresReceipt: true,
      requiresReference: true,
      copyableFields: [
        { label: "Easypaisa Number", value: config.easypaisaNumber },
        ...(config.bankAccountTitle
          ? [{ label: "Account Title", value: config.bankAccountTitle }]
          : []),
      ],
    });
  }

  if (config.jazzcashNumber) {
    methods.push({
      method: "JAZZCASH",
      label: "JazzCash",
      requiresReceipt: true,
      requiresReference: true,
      copyableFields: [
        { label: "JazzCash Number", value: config.jazzcashNumber },
        ...(config.bankAccountTitle
          ? [{ label: "Account Title", value: config.bankAccountTitle }]
          : []),
      ],
    });
  }

  if (config.bankName && config.bankIban && config.bankAccountTitle) {
    methods.push({
      method: "BANK_IBFT",
      label: "Bank IBFT",
      requiresReceipt: true,
      requiresReference: true,
      copyableFields: [
        { label: "Bank Name", value: config.bankName },
        { label: "Account Title", value: config.bankAccountTitle },
        { label: "IBAN", value: config.bankIban },
      ],
    });
  }

  if (config.allowCashAtVenue) {
    methods.push({
      method: "CASH_AT_VENUE",
      label: "Cash at Venue",
      requiresReceipt: false,
      requiresReference: false,
      copyableFields: [],
    });
  }

  return methods;
}

export function normalizePaymentReference(rawReference: string): string {
  const normalized = rawReference
    .trim()
    .toUpperCase()
    .replace(/[^A-Z0-9]/g, "");

  if (normalized.length < 4 || normalized.length > 64) {
    throw new BadRequestError(
      "Transaction reference / TID must contain between 4 and 64 letters or digits.",
      { code: "INVALID_PAYMENT_REFERENCE" }
    );
  }
  return normalized;
}

export function computePaymentScopeKey(
  organizationId: string | null | undefined,
  eventId: string
): string {
  const org = typeof organizationId === "string" ? organizationId.trim() : "";
  return org ? `ORG:${org}` : `EVENT:${eventId}`;
}

export function resolveEventFeePkr(event: any): number {
  if (!event) return 0;
  if (typeof event.entryFeePkr === "number" && Number.isFinite(event.entryFeePkr)) {
    return Math.max(0, Math.round(event.entryFeePkr));
  }
  const step1 = event.step1Config && typeof event.step1Config === "object" ? event.step1Config : null;
  if (step1 && typeof step1.entryFeePkr === "number" && Number.isFinite(step1.entryFeePkr)) {
    return Math.max(0, Math.round(step1.entryFeePkr));
  }
  if (typeof event.registrationFeeCents === "number" && event.registrationFeeCents > 0) {
    return Math.max(0, Math.round(event.registrationFeeCents / 100));
  }
  return 0;
}

function decodeBase64Receipt(rawBase64: string): Buffer {
  const cleaned = rawBase64
    .trim()
    .replace(/^data:image\/[a-zA-Z0-9.+-]+;base64,/i, "")
    .replace(/\s+/g, "");
  if (!cleaned || !/^[A-Za-z0-9+/=]+$/.test(cleaned)) {
    throw new BadRequestError("Receipt image must be valid base64 image data.", {
      code: "INVALID_RECEIPT_ENCODING",
    });
  }
  const buf = Buffer.from(cleaned, "base64");
  if (buf.length === 0) {
    throw new BadRequestError("Payment receipt image payload is empty.", {
      code: "EMPTY_RECEIPT_IMAGE",
    });
  }
  return buf;
}

function isPgUniqueViolation(err: any): { isUnique: boolean; constraint?: string } {
  const code = err?.code || err?.cause?.code;
  const message = String(err?.message || err?.cause?.message || "");
  if (code === "23505" || message.includes("duplicate key value violates unique constraint")) {
    const constraint =
      err?.constraint ||
      err?.cause?.constraint ||
      (message.includes("active_ref_unique")
        ? "idx_manual_payment_submissions_active_ref_unique"
        : message.includes("active_reg_unique")
          ? "idx_manual_payment_submissions_active_reg_unique"
          : undefined);
    return { isUnique: true, constraint };
  }
  return { isUnique: false };
}

export class PkrTournamentPaymentService {
  private static async loadEffectiveConfigForEvent(event: any): Promise<PkrPaymentConfig> {
    let orgConfig: unknown = null;
    if (event.organizationId) {
      const [org] = await db
        .select()
        .from(organizations)
        .where(eq(organizations.id, event.organizationId))
        .limit(1);
      orgConfig = (org as any)?.pkrPaymentConfig ?? null;
    }
    const eventConfig =
      (event as any).pkrPaymentConfig ??
      ((event as any).step1Config && typeof (event as any).step1Config === "object"
        ? (event as any).step1Config.pkrPaymentConfig
        : null);
    return mergePkrPaymentConfigs(orgConfig, eventConfig);
  }

  /**
   * Organizer / Admin: read event PKR payment configuration (with org defaults resolved).
   */
  static async getEventPaymentConfigForOrganizer(eventId: string, actorId: string) {
    const [event] = await db.select().from(events).where(eq(events.id, eventId)).limit(1);
    if (!event) {
      throw new NotFoundError("Tournament event not found.");
    }
    await TournamentService.authorizeEventModification(event, actorId, "manage payment settings for");

    const effectiveConfig = await this.loadEffectiveConfigForEvent(event);
    const entryFeePkr = resolveEventFeePkr(event);

    return {
      eventId: event.id,
      organizationId: event.organizationId ?? null,
      entryFeePkr,
      isFree: entryFeePkr <= 0,
      config: effectiveConfig,
      enabledMethods: buildEnabledPkrMethods(effectiveConfig),
    };
  }

  /**
   * Organizer / Admin: configure event-level manual PKR payment accounts & instructions.
   */
  static async updateEventPaymentConfig(
    eventId: string,
    actorId: string,
    input: Partial<PkrPaymentConfig> & { entryFeePkr?: number }
  ) {
    const [event] = await db.select().from(events).where(eq(events.id, eventId)).limit(1);
    if (!event) {
      throw new NotFoundError("Tournament event not found.");
    }
    await TournamentService.authorizeEventModification(event, actorId, "update payment settings for");

    if (event.status === "CANCELLED" || event.status === "COMPLETED") {
      throw new ConflictError(`Cannot modify payment settings for a ${event.status.toLowerCase()} event.`);
    }

    const normalizedConfig = normalizePkrPaymentConfig(input);
    const hasPartialBank =
      Boolean(normalizedConfig.bankName || normalizedConfig.bankIban || normalizedConfig.bankAccountTitle) &&
      !(normalizedConfig.bankName && normalizedConfig.bankIban && normalizedConfig.bankAccountTitle);
    if (hasPartialBank) {
      throw new BadRequestError(
        "Bank IBFT requires bank name, IBAN, and account title together (or leave all bank fields empty).",
        { code: "INCOMPLETE_BANK_IBFT_CONFIG" }
      );
    }

    const nextEntryFeePkr =
      input.entryFeePkr !== undefined
        ? Math.max(0, Math.round(Number(input.entryFeePkr)))
        : resolveEventFeePkr(event);

    const existingStep1 =
      (event as any).step1Config && typeof (event as any).step1Config === "object"
        ? { ...(event as any).step1Config }
        : {};

    const existingEventOverride =
      (event as any).pkrPaymentConfig && typeof (event as any).pkrPaymentConfig === "object"
        ? { ...((event as any).pkrPaymentConfig as Record<string, unknown>) }
        : {};
    const partialOverride: Record<string, unknown> = { ...existingEventOverride };
    const configKeys: Array<keyof PkrPaymentConfig> = [
      "raastId",
      "easypaisaNumber",
      "jazzcashNumber",
      "bankName",
      "bankIban",
      "bankAccountTitle",
      "paymentInstructions",
      "allowCashAtVenue",
    ];
    for (const key of configKeys) {
      if (Object.prototype.hasOwnProperty.call(input, key)) {
        partialOverride[key] = normalizedConfig[key];
      }
    }

    const nextStep1 = {
      ...existingStep1,
      entryFeePkr: nextEntryFeePkr,
      pkrPaymentConfig: partialOverride,
    };

    const previewMerged = await this.loadEffectiveConfigForEvent({
      ...event,
      pkrPaymentConfig: partialOverride,
    });
    const enabledMethods = buildEnabledPkrMethods(previewMerged);
    const nextPaymentMethod =
      nextEntryFeePkr > 0 && enabledMethods.length > 0
        ? "PKR_MANUAL"
        : event.paymentMethod;

    const [updatedEvent] = await db
      .update(events)
      .set({
        entryFeePkr: nextEntryFeePkr,
        registrationFeeCents: nextEntryFeePkr * 100,
        paymentMethod: nextPaymentMethod,
        pkrPaymentConfig: partialOverride,
        step1Config: nextStep1,
        updatedAt: new Date(),
      })
      .where(eq(events.id, eventId))
      .returning();

    await auditLedgerService.logEvent({
      actorId,
      entityType: "events",
      entityId: eventId,
      action: "PKR_PAYMENT_CONFIG_UPDATED",
      payload: {
        eventId,
        entryFeePkr: nextEntryFeePkr,
        enabledMethods: enabledMethods.map((m) => m.method),
        allowCashAtVenue: normalizedConfig.allowCashAtVenue,
      },
    });

    const effectiveConfig = await this.loadEffectiveConfigForEvent(updatedEvent);
    const effectiveEnabledMethods = buildEnabledPkrMethods(effectiveConfig);

    return {
      eventId: updatedEvent.id,
      entryFeePkr: nextEntryFeePkr,
      isFree: nextEntryFeePkr <= 0,
      paymentMethod: updatedEvent.paymentMethod,
      config: normalizedConfig,
      effectiveConfig,
      enabledMethods: nextEntryFeePkr <= 0 ? [] : effectiveEnabledMethods,
    };
  }

  /**
   * Organization / Admin: set default PKR receiving accounts for an organization.
   */
  static async updateOrganizationPaymentConfig(
    organizationId: string,
    actorId: string,
    actorRole: string,
    input: Partial<PkrPaymentConfig>
  ) {
    const [org] = await db
      .select()
      .from(organizations)
      .where(eq(organizations.id, organizationId))
      .limit(1);
    if (!org) {
      throw new NotFoundError("Organization not found.");
    }

    const isSameOrg = actorId === org.id;
    const isAdmin =
      actorRole === UserRole.SYSTEM_ADMIN || actorRole === UserRole.NATIONAL_DIRECTOR;
    if (!isSameOrg && !isAdmin) {
      throw new ForbiddenError(
        "Only the organization account or a federation admin can update default organization payment details."
      );
    }

    const normalizedConfig = normalizePkrPaymentConfig(input);
    const hasPartialBank =
      Boolean(normalizedConfig.bankName || normalizedConfig.bankIban || normalizedConfig.bankAccountTitle) &&
      !(normalizedConfig.bankName && normalizedConfig.bankIban && normalizedConfig.bankAccountTitle);
    if (hasPartialBank) {
      throw new BadRequestError(
        "Bank IBFT requires bank name, IBAN, and account title together (or leave all bank fields empty).",
        { code: "INCOMPLETE_BANK_IBFT_CONFIG" }
      );
    }

    await db
      .update(organizations)
      .set({
        pkrPaymentConfig: normalizedConfig,
        updatedAt: new Date(),
      })
      .where(eq(organizations.id, organizationId));

    await auditLedgerService.logEvent({
      actorId,
      entityType: "organizations",
      entityId: organizationId,
      action: "ORG_PKR_PAYMENT_CONFIG_UPDATED",
      payload: {
        organizationId,
        enabledMethods: buildEnabledPkrMethods(normalizedConfig).map((m) => m.method),
        allowCashAtVenue: normalizedConfig.allowCashAtVenue,
      },
    });

    return {
      organizationId,
      config: normalizedConfig,
      enabledMethods: buildEnabledPkrMethods(normalizedConfig),
    };
  }

  /**
   * Athlete-facing: returns exact PKR fee, ONLY organizer-enabled payment methods,
   * payment instructions, and the athlete's latest submission status for this event.
   */
  static async getAthletePaymentOptions(eventId: string, userId: string) {
    const [event] = await db.select().from(events).where(eq(events.id, eventId)).limit(1);
    if (!event) {
      throw new NotFoundError("Tournament event not found.");
    }

    const entryFeePkr = resolveEventFeePkr(event);
    const effectiveConfig = await this.loadEffectiveConfigForEvent(event);
    const enabledMethods =
      entryFeePkr <= 0 ? [] : buildEnabledPkrMethods(effectiveConfig);

    const [profile] = await db
      .select()
      .from(athleteProfiles)
      .where(eq(athleteProfiles.userId, userId))
      .limit(1);

    let registration: any = null;
    let latestSubmission: any = null;
    if (profile) {
      const regs = await db
        .select()
        .from(eventRegistrations)
        .where(
          and(
            eq(eventRegistrations.eventId, eventId),
            eq(eventRegistrations.athleteId, profile.id)
          )
        );
      registration = regs.find((r) => r.status !== "REJECTED") ?? regs[0] ?? null;

      if (registration) {
        const subs = await db
          .select()
          .from(manualPaymentSubmissions)
          .where(eq(manualPaymentSubmissions.registrationId, registration.id))
          .orderBy(desc(manualPaymentSubmissions.submittedAt));
        const sub = subs[0];
        if (sub) {
          latestSubmission = {
            id: sub.id,
            registrationId: sub.registrationId,
            paymentMethod: sub.paymentMethod,
            amountPkr: sub.amountPkr,
            currency: sub.currency,
            rawReference: sub.rawReference,
            normalizedReference: sub.normalizedReference,
            status: sub.status,
            rejectionReason: sub.rejectionReason ?? null,
            hasReceipt: Boolean(sub.receiptFileKey),
            submittedAt: sub.submittedAt,
            reviewedAt: sub.reviewedAt ?? null,
            cashCollectedAt: sub.cashCollectedAt ?? null,
          };
        }
      }
    }

    return {
      eventId: event.id,
      eventName: event.name,
      currency: "PKR",
      entryFeePkr,
      isFree: entryFeePkr <= 0,
      paymentModel: "MANUAL_TRANSFER_VERIFICATION",
      paymentInstructions: effectiveConfig.paymentInstructions,
      enabledMethods,
      registration: registration
        ? {
            id: registration.id,
            status: registration.status,
            paymentStatus: registration.paymentStatus ?? (entryFeePkr <= 0 ? "FREE" : "AWAITING_SUBMISSION"),
            division: registration.division,
            weightClass: registration.weightClass,
            arm: registration.arm,
            guestCount: registration.guestCount ?? 0,
            paymentConfirmedByOrganizer: registration.paymentConfirmedByOrganizer === true,
          }
        : null,
      latestSubmission,
    };
  }

  /**
   * Athlete: submit manual PKR payment proof (electronic transfer with normalized ref +
   * private JPEG/PNG receipt) OR select Cash at Venue (no ref/receipt required).
   */
  static async submitManualPayment(params: {
    eventId: string;
    registrationId: string;
    callerUserId: string;
    paymentMethod: PkrPaymentMethod;
    amountPkr?: number;
    reference?: string;
    receiptImageBase64?: string;
    receiptMimeType?: string;
    /** Test-only hook to exercise DB failure cleanup deterministically */
    __simulateDbFailureAfterUpload?: boolean;
  }) {
    const [event] = await db.select().from(events).where(eq(events.id, params.eventId)).limit(1);
    if (!event) {
      throw new NotFoundError("Tournament event not found.");
    }
    if (event.status === "CANCELLED" || event.status === "COMPLETED") {
      throw new ConflictError(`Cannot submit payment for a ${event.status.toLowerCase()} event.`);
    }
    if (event.status === "DRAFT") {
      throw new BadRequestError("Cannot submit payment for an unpublished draft event.");
    }

    const authoritativeFeePkr = resolveEventFeePkr(event);
    if (authoritativeFeePkr <= 0) {
      throw new BadRequestError(
        "This tournament has a 0 PKR entry fee and does not require manual payment submission.",
        { code: "EVENT_IS_FREE" }
      );
    }

    if (params.amountPkr !== undefined && Math.round(params.amountPkr) !== authoritativeFeePkr) {
      throw new BadRequestError(
        `Submitted amount (PKR ${params.amountPkr}) does not match the official tournament fee (PKR ${authoritativeFeePkr}).`,
        { code: "PAYMENT_AMOUNT_MISMATCH" }
      );
    }

    const [registration] = await db
      .select()
      .from(eventRegistrations)
      .where(eq(eventRegistrations.id, params.registrationId))
      .limit(1);

    if (!registration || registration.eventId !== event.id) {
      throw new NotFoundError("Tournament registration not found for this event.");
    }

    const [athlete] = await db
      .select()
      .from(athleteProfiles)
      .where(eq(athleteProfiles.id, registration.athleteId))
      .limit(1);

    if (!athlete || athlete.userId !== params.callerUserId) {
      throw new ForbiddenError("You can only submit payment proof for your own tournament registration.");
    }

    if (
      registration.status === "CANCELLED" ||
      registration.status === "WITHDRAWN" ||
      registration.status === "REJECTED"
    ) {
      throw new ConflictError(`Cannot submit payment for a ${registration.status.toLowerCase()} registration.`);
    }

    if (registration.paymentConfirmedByOrganizer || registration.status === "APPROVED") {
      throw new ConflictError("Payment for this registration has already been verified.", {
        code: "PAYMENT_ALREADY_VERIFIED",
      });
    }

    // Re-enforce WO-02 Tier 1 + Tier 2 official event eligibility
    await IdentityVerificationService.assertOfficialEventEligibility({
      athleteUserId: athlete.userId,
      eventId: event.id,
      eventStartDate: event.startDate ?? null,
      division: registration.division,
      eventStep1Config:
        (event as any).step1Config && typeof (event as any).step1Config === "object"
          ? (event as any).step1Config
          : null,
    });

    const effectiveConfig = await this.loadEffectiveConfigForEvent(event);
    const enabledMethods = buildEnabledPkrMethods(effectiveConfig);
    const isMethodEnabled = enabledMethods.some((m) => m.method === params.paymentMethod);
    if (!isMethodEnabled) {
      throw new BadRequestError(
        `Payment method ${params.paymentMethod} is not enabled by the organizer for this event.`,
        { code: "PAYMENT_METHOD_NOT_ENABLED" }
      );
    }

    const isElectronic = PKR_ELECTRONIC_METHODS.has(params.paymentMethod);
    let rawReference: string | null = null;
    let normalizedReference: string | null = null;
    let uploadedReceipt: {
      fileKey: string;
      bucketName: string;
      sha256Hash: string;
      mimeType: string;
      sizeBytes: number;
    } | null = null;

    if (isElectronic) {
      if (!params.reference || !params.reference.trim()) {
        throw new BadRequestError(
          "Transaction reference / TID is required for electronic transfers.",
          { code: "PAYMENT_REFERENCE_REQUIRED" }
        );
      }
      rawReference = params.reference.trim().slice(0, 160);
      normalizedReference = normalizePaymentReference(rawReference);

      if (!params.receiptImageBase64 || !params.receiptMimeType) {
        throw new BadRequestError(
          "A JPEG or PNG payment receipt screenshot is required for electronic transfers.",
          { code: "PAYMENT_RECEIPT_REQUIRED" }
        );
      }

      const rawBuffer = decodeBase64Receipt(params.receiptImageBase64);
      uploadedReceipt = await StorageService.uploadPrivatePaymentReceiptImage(
        event.id,
        registration.id,
        params.receiptMimeType,
        rawBuffer
      );
    }

    const scopeKey = computePaymentScopeKey(event.organizationId, event.id);
    const submissionStatus = isElectronic ? "PENDING_VERIFICATION" : "CASH_DUE_AT_VENUE";

    try {
      const result = await db.transaction(async (tx) => {
        if (params.__simulateDbFailureAfterUpload) {
          throw new Error("Simulated database persistence failure after receipt upload");
        }

        // Prevent duplicate active submissions for the same registration (REJECTED rows allow resubmission)
        const activeRegSubs = await tx
          .select()
          .from(manualPaymentSubmissions)
          .where(
            and(
              eq(manualPaymentSubmissions.registrationId, registration.id),
              inArray(manualPaymentSubmissions.status, [
                "PENDING_VERIFICATION",
                "CASH_DUE_AT_VENUE",
                "VERIFIED",
              ])
            )
          );
        if (activeRegSubs.length > 0) {
          throw new ConflictError(
            "An active payment submission already exists for this registration.",
            { code: "ACTIVE_PAYMENT_SUBMISSION_EXISTS" }
          );
        }

        // Prevent duplicate reference across same org (or same event when org is NULL) while PENDING_VERIFICATION or VERIFIED
        if (isElectronic && normalizedReference) {
          const dupRefSubs = await tx
            .select()
            .from(manualPaymentSubmissions)
            .where(
              and(
                eq(manualPaymentSubmissions.scopeKey, scopeKey),
                eq(manualPaymentSubmissions.paymentMethod, params.paymentMethod),
                eq(manualPaymentSubmissions.normalizedReference, normalizedReference),
                inArray(manualPaymentSubmissions.status, ["PENDING_VERIFICATION", "VERIFIED"])
              )
            );
          if (dupRefSubs.length > 0) {
            throw new ConflictError(
              "This payment reference / TID has already been used for another pending or verified submission.",
              { code: "DUPLICATE_PAYMENT_REFERENCE" }
            );
          }
        }

        const now = new Date();
        const [created] = await tx
          .insert(manualPaymentSubmissions)
          .values({
            eventId: event.id,
            organizationId: event.organizationId ?? null,
            scopeKey,
            registrationId: registration.id,
            athleteId: athlete.id,
            userId: athlete.userId,
            paymentMethod: params.paymentMethod,
            amountPkr: authoritativeFeePkr,
            currency: "PKR",
            rawReference,
            normalizedReference,
            receiptBucket: uploadedReceipt?.bucketName ?? null,
            receiptFileKey: uploadedReceipt?.fileKey ?? null,
            receiptMimeType: uploadedReceipt?.mimeType ?? null,
            receiptSizeBytes: uploadedReceipt?.sizeBytes ?? null,
            receiptSha256: uploadedReceipt?.sha256Hash ?? null,
            status: submissionStatus,
            rejectionReason: null,
            reviewVersion: 0,
            submittedAt: now,
            updatedAt: now,
          })
          .returning();

        const [updatedReg] = await tx
          .update(eventRegistrations)
          .set({
            status: "PENDING_PAYMENT",
            paymentStatus: submissionStatus,
            paymentAmountPkr: authoritativeFeePkr,
            paymentConfirmedByOrganizer: false,
            updatedAt: now,
          })
          .where(eq(eventRegistrations.id, registration.id))
          .returning();

        return { submission: created, registration: updatedReg };
      });

      await auditLedgerService.logEvent({
        actorId: params.callerUserId,
        entityType: "manual_payment_submissions",
        entityId: result.submission.id,
        action: isElectronic ? "PKR_PAYMENT_SUBMITTED" : "PKR_CASH_AT_VENUE_SELECTED",
        payload: {
          eventId: event.id,
          registrationId: registration.id,
          athleteId: athlete.id,
          paymentMethod: params.paymentMethod,
          amountPkr: authoritativeFeePkr,
          normalizedReference,
          status: submissionStatus,
        },
      });

      return {
        submission: {
          id: result.submission.id,
          eventId: result.submission.eventId,
          registrationId: result.submission.registrationId,
          paymentMethod: result.submission.paymentMethod,
          amountPkr: result.submission.amountPkr,
          currency: result.submission.currency,
          rawReference: result.submission.rawReference,
          normalizedReference: result.submission.normalizedReference,
          status: result.submission.status,
          hasReceipt: Boolean(result.submission.receiptFileKey),
          submittedAt: result.submission.submittedAt,
        },
        registration: result.registration,
      };
    } catch (err) {
      // Guaranteed storage cleanup when DB transaction fails or hits a unique constraint collision
      if (uploadedReceipt) {
        try {
          await StorageService.deletePrivateObject(
            uploadedReceipt.bucketName,
            uploadedReceipt.fileKey
          );
        } catch (cleanupErr) {
          logger.error(
            { cleanupErr, fileKey: uploadedReceipt.fileKey },
            "Failed to clean up orphaned payment receipt object after DB error"
          );
        }
      }

      const pgUnique = isPgUniqueViolation(err);
      if (pgUnique.isUnique) {
        if (pgUnique.constraint?.includes("active_ref_unique")) {
          throw new ConflictError(
            "This payment reference / TID has already been used for another pending or verified submission.",
            { code: "DUPLICATE_PAYMENT_REFERENCE" }
          );
        }
        throw new ConflictError(
          "An active payment submission already exists for this registration.",
          { code: "ACTIVE_PAYMENT_SUBMISSION_EXISTS" }
        );
      }
      throw err;
    }
  }

  /**
   * Organizer / Director / Admin: list payment submissions for an event.
   */
  static async listEventPayments(eventId: string, actorId: string, statusFilter?: string) {
    const [event] = await db.select().from(events).where(eq(events.id, eventId)).limit(1);
    if (!event) {
      throw new NotFoundError("Tournament event not found.");
    }
    await TournamentService.authorizeEventModification(event, actorId, "review payments for");

    const rows = await db
      .select()
      .from(manualPaymentSubmissions)
      .where(
        statusFilter
          ? and(
              eq(manualPaymentSubmissions.eventId, eventId),
              eq(manualPaymentSubmissions.status, statusFilter.toUpperCase())
            )
          : eq(manualPaymentSubmissions.eventId, eventId)
      )
      .orderBy(desc(manualPaymentSubmissions.submittedAt));

    const regIds = Array.from(new Set(rows.map((r) => r.registrationId)));
    const athleteIds = Array.from(new Set(rows.map((r) => r.athleteId)));

    const regs =
      regIds.length > 0
        ? await db.select().from(eventRegistrations).where(inArray(eventRegistrations.id, regIds))
        : [];
    const profiles =
      athleteIds.length > 0
        ? await db.select().from(athleteProfiles).where(inArray(athleteProfiles.id, athleteIds))
        : [];

    const regById = new Map(regs.map((r) => [r.id, r]));
    const profileById = new Map(profiles.map((p) => [p.id, p]));

    return rows.map((row) => {
      const reg = regById.get(row.registrationId);
      const prof = profileById.get(row.athleteId);
      return {
        id: row.id,
        eventId: row.eventId,
        registrationId: row.registrationId,
        athleteId: row.athleteId,
        userId: row.userId,
        athleteName: reg?.athleteFullName || prof?.displayName || "ArmSphere Athlete",
        division: reg?.division ?? null,
        weightClass: reg?.weightClass ?? null,
        arm: reg?.arm ?? null,
        registrationStatus: reg?.status ?? null,
        paymentMethod: row.paymentMethod,
        amountPkr: row.amountPkr,
        currency: row.currency,
        rawReference: row.rawReference,
        normalizedReference: row.normalizedReference,
        status: row.status,
        rejectionReason: row.rejectionReason ?? null,
        hasReceipt: Boolean(row.receiptFileKey),
        reviewVersion: row.reviewVersion,
        reviewedByUserId: row.reviewedByUserId ?? null,
        reviewedAt: row.reviewedAt ?? null,
        cashCollectedByUserId: row.cashCollectedByUserId ?? null,
        cashCollectedAt: row.cashCollectedAt ?? null,
        submittedAt: row.submittedAt,
      };
    });
  }

  /**
   * Generates a short-lived signed URL for private receipt inspection.
   * Strictly authorized ONLY for the submitting athlete OR the event's authorized organizer/director/admin.
   */
  static async getAuthorizedReceiptUrl(submissionId: string, actorId: string) {
    const [submission] = await db
      .select()
      .from(manualPaymentSubmissions)
      .where(eq(manualPaymentSubmissions.id, submissionId))
      .limit(1);

    if (!submission) {
      throw new NotFoundError("Payment submission not found.");
    }

    const isSubmittingAthlete = submission.userId === actorId;
    if (!isSubmittingAthlete) {
      const [event] = await db
        .select()
        .from(events)
        .where(eq(events.id, submission.eventId))
        .limit(1);
      if (!event) {
        throw new NotFoundError("Tournament event not found.");
      }
      await TournamentService.authorizeEventModification(
        event,
        actorId,
        "view payment receipts for"
      );
    }

    if (!submission.receiptBucket || !submission.receiptFileKey) {
      throw new NotFoundError("No receipt image is attached to this payment submission.");
    }

    const signed = await StorageService.generateShortLivedPaymentReceiptUrl(
      submission.receiptBucket,
      submission.receiptFileKey,
      180
    );

    return {
      submissionId: submission.id,
      mimeType: submission.receiptMimeType,
      sizeBytes: submission.receiptSizeBytes,
      ...signed,
    };
  }

  /**
   * Organizer / Director / Admin: Approve or Reject a manual PKR electronic transfer submission.
   * Idempotent on repeat identical decisions; concurrency-safe via reviewVersion & row locking.
   */
  static async reviewPaymentSubmission(params: {
    submissionId: string;
    actorId: string;
    decision: "APPROVE" | "REJECT";
    rejectionReason?: string;
    expectedReviewVersion?: number;
  }) {
    const [initialSub] = await db
      .select()
      .from(manualPaymentSubmissions)
      .where(eq(manualPaymentSubmissions.id, params.submissionId))
      .limit(1);

    if (!initialSub) {
      throw new NotFoundError("Payment submission not found.");
    }

    const [event] = await db
      .select()
      .from(events)
      .where(eq(events.id, initialSub.eventId))
      .limit(1);

    if (!event) {
      throw new NotFoundError("Tournament event not found.");
    }

    await TournamentService.authorizeEventModification(event, params.actorId, "review payments for");

    if (event.status === "CANCELLED" || event.status === "COMPLETED") {
      throw new ConflictError(`Cannot review payments for a ${event.status.toLowerCase()} event.`);
    }

    const trimmedReason = params.rejectionReason?.trim() ?? "";
    if (params.decision === "REJECT" && trimmedReason.length < 3) {
      throw new BadRequestError(
        "A clear rejection reason (at least 3 characters) is required when rejecting payment proof.",
        { code: "REJECTION_REASON_REQUIRED" }
      );
    }

    const txResult = await db.transaction(async (tx) => {
      const [sub] = await tx
        .select()
        .from(manualPaymentSubmissions)
        .where(eq(manualPaymentSubmissions.id, params.submissionId))
        .for("update")
        .limit(1);

      if (!sub) {
        throw new NotFoundError("Payment submission not found.");
      }

      const [reg] = await tx
        .select()
        .from(eventRegistrations)
        .where(eq(eventRegistrations.id, sub.registrationId))
        .for("update")
        .limit(1);

      if (!reg) {
        throw new NotFoundError("Associated event registration not found.");
      }

      if (
        params.expectedReviewVersion !== undefined &&
        sub.reviewVersion !== params.expectedReviewVersion
      ) {
        throw new ConflictError(
          "This payment submission was already updated by another reviewer. Refresh and try again.",
          { code: "PAYMENT_REVIEW_CONFLICT" }
        );
      }

      if (params.decision === "APPROVE") {
        if (sub.status === "VERIFIED") {
          return { submission: sub, registration: reg, idempotent: true, transition: null as null | "APPROVED" | "REJECTED" };
        }
        if (sub.status === "REJECTED") {
          throw new ConflictError(
            "Cannot approve a rejected payment submission. The athlete must submit new payment proof.",
            { code: "PAYMENT_ALREADY_REJECTED" }
          );
        }

        const now = new Date();
        const [updatedSub] = await tx
          .update(manualPaymentSubmissions)
          .set({
            status: "VERIFIED",
            rejectionReason: null,
            reviewedByUserId: params.actorId,
            reviewedAt: now,
            reviewVersion: (sub.reviewVersion ?? 0) + 1,
            updatedAt: now,
          })
          .where(
            and(
              eq(manualPaymentSubmissions.id, sub.id),
              eq(manualPaymentSubmissions.reviewVersion, sub.reviewVersion ?? 0)
            )
          )
          .returning();

        if (!updatedSub) {
          throw new ConflictError("Concurrent review conflict detected.", {
            code: "PAYMENT_REVIEW_CONFLICT",
          });
        }

        const [updatedReg] = await tx
          .update(eventRegistrations)
          .set({
            status: "APPROVED",
            approvedBy: params.actorId,
            paymentConfirmedByOrganizer: true,
            paymentConfirmedAt: now,
            paymentStatus: "VERIFIED",
            updatedAt: now,
          })
          .where(eq(eventRegistrations.id, reg.id))
          .returning();

        return { submission: updatedSub, registration: updatedReg, idempotent: false, transition: "APPROVED" as const };
      }

      // REJECT flow
      if (sub.status === "REJECTED") {
        return { submission: sub, registration: reg, idempotent: true, transition: null as null | "APPROVED" | "REJECTED" };
      }
      if (sub.status === "VERIFIED") {
        throw new ConflictError(
          "Cannot reject a payment that has already been verified.",
          { code: "PAYMENT_ALREADY_VERIFIED" }
        );
      }

      const now = new Date();
      const [updatedSub] = await tx
        .update(manualPaymentSubmissions)
        .set({
          status: "REJECTED",
          rejectionReason: trimmedReason,
          reviewedByUserId: params.actorId,
          reviewedAt: now,
          reviewVersion: (sub.reviewVersion ?? 0) + 1,
          updatedAt: now,
        })
        .where(
          and(
            eq(manualPaymentSubmissions.id, sub.id),
            eq(manualPaymentSubmissions.reviewVersion, sub.reviewVersion ?? 0)
          )
        )
        .returning();

      if (!updatedSub) {
        throw new ConflictError("Concurrent review conflict detected.", {
          code: "PAYMENT_REVIEW_CONFLICT",
        });
      }

      const [updatedReg] = await tx
        .update(eventRegistrations)
        .set({
          status: "PENDING_PAYMENT",
          paymentConfirmedByOrganizer: false,
          paymentStatus: "REJECTED",
          updatedAt: now,
        })
        .where(eq(eventRegistrations.id, reg.id))
        .returning();

      return { submission: updatedSub, registration: updatedReg, idempotent: false, transition: "REJECTED" as const };
    });

    if (!txResult.idempotent && txResult.transition === "APPROVED") {
      await auditLedgerService.logEvent({
        actorId: params.actorId,
        entityType: "manual_payment_submissions",
        entityId: txResult.submission.id,
        action: "PKR_PAYMENT_APPROVED",
        payload: {
          eventId: event.id,
          registrationId: txResult.registration.id,
          submissionId: txResult.submission.id,
          athleteId: txResult.submission.athleteId,
          paymentMethod: txResult.submission.paymentMethod,
          amountPkr: txResult.submission.amountPkr,
          normalizedReference: txResult.submission.normalizedReference,
          reviewedBy: params.actorId,
        },
      });

      await this.safeNotifyAthlete({
        userId: txResult.submission.userId,
        title: "Tournament Payment Verified",
        content: `Your PKR ${txResult.submission.amountPkr} entry fee for ${event.name} has been verified. Your registration is now confirmed.`,
        priority: "MEDIUM",
        groupId: `pkr_pay_verified_${txResult.submission.id}`,
        metadata: {
          type: "PAYMENT_VERIFIED",
          paymentStatus: "VERIFIED",
          eventId: event.id,
          registrationId: txResult.registration.id,
          submissionId: txResult.submission.id,
          amountPkr: txResult.submission.amountPkr,
          route: `/tournament/${event.id}/register`,
        },
      });
    } else if (!txResult.idempotent && txResult.transition === "REJECTED") {
      await auditLedgerService.logEvent({
        actorId: params.actorId,
        entityType: "manual_payment_submissions",
        entityId: txResult.submission.id,
        action: "PKR_PAYMENT_REJECTED",
        payload: {
          eventId: event.id,
          registrationId: txResult.registration.id,
          submissionId: txResult.submission.id,
          athleteId: txResult.submission.athleteId,
          paymentMethod: txResult.submission.paymentMethod,
          amountPkr: txResult.submission.amountPkr,
          normalizedReference: txResult.submission.normalizedReference,
          rejectionReason: trimmedReason,
          reviewedBy: params.actorId,
        },
      });

      await this.safeNotifyAthlete({
        userId: txResult.submission.userId,
        title: "Payment Proof Rejected — Action Needed",
        content: `Your PKR ${txResult.submission.amountPkr} payment proof for ${event.name} was rejected: ${trimmedReason}. Please resubmit valid proof.`,
        priority: "HIGH",
        groupId: `pkr_pay_rejected_${txResult.submission.id}`,
        metadata: {
          type: "PAYMENT_REJECTED",
          paymentStatus: "REJECTED",
          rejectionReason: trimmedReason,
          eventId: event.id,
          registrationId: txResult.registration.id,
          submissionId: txResult.submission.id,
          amountPkr: txResult.submission.amountPkr,
          route: `/tournament/${event.id}/register`,
        },
      });
    }

    return txResult;
  }

  /**
   * Organizer / Director / Admin: confirm at-venue cash collection for CASH_AT_VENUE registrations.
   * Idempotent & concurrency-safe.
   */
  static async confirmCashAtVenueCollection(submissionId: string, actorId: string) {
    const [initialSub] = await db
      .select()
      .from(manualPaymentSubmissions)
      .where(eq(manualPaymentSubmissions.id, submissionId))
      .limit(1);

    if (!initialSub) {
      throw new NotFoundError("Payment submission not found.");
    }
    if (initialSub.paymentMethod !== "CASH_AT_VENUE") {
      throw new BadRequestError(
        "Cash-at-venue confirmation is only valid for CASH_AT_VENUE payment submissions.",
        { code: "NOT_CASH_AT_VENUE" }
      );
    }

    const [event] = await db
      .select()
      .from(events)
      .where(eq(events.id, initialSub.eventId))
      .limit(1);
    if (!event) {
      throw new NotFoundError("Tournament event not found.");
    }

    await TournamentService.authorizeEventModification(
      event,
      actorId,
      "confirm cash-at-venue payment for"
    );

    const txResult = await db.transaction(async (tx) => {
      const [sub] = await tx
        .select()
        .from(manualPaymentSubmissions)
        .where(eq(manualPaymentSubmissions.id, submissionId))
        .for("update")
        .limit(1);

      if (!sub) {
        throw new NotFoundError("Payment submission not found.");
      }

      const [reg] = await tx
        .select()
        .from(eventRegistrations)
        .where(eq(eventRegistrations.id, sub.registrationId))
        .for("update")
        .limit(1);

      if (!reg) {
        throw new NotFoundError("Associated event registration not found.");
      }

      if (sub.status === "VERIFIED") {
        return { submission: sub, registration: reg, idempotent: true };
      }
      if (sub.status === "REJECTED") {
        throw new ConflictError("Cannot confirm cash collection on a rejected submission.", {
          code: "PAYMENT_ALREADY_REJECTED",
        });
      }

      const now = new Date();
      const [updatedSub] = await tx
        .update(manualPaymentSubmissions)
        .set({
          status: "VERIFIED",
          reviewedByUserId: actorId,
          reviewedAt: now,
          cashCollectedByUserId: actorId,
          cashCollectedAt: now,
          reviewVersion: (sub.reviewVersion ?? 0) + 1,
          updatedAt: now,
        })
        .where(
          and(
            eq(manualPaymentSubmissions.id, sub.id),
            eq(manualPaymentSubmissions.reviewVersion, sub.reviewVersion ?? 0)
          )
        )
        .returning();

      if (!updatedSub) {
        throw new ConflictError("Concurrent cash confirmation conflict detected.", {
          code: "PAYMENT_REVIEW_CONFLICT",
        });
      }

      const [updatedReg] = await tx
        .update(eventRegistrations)
        .set({
          status: "APPROVED",
          approvedBy: actorId,
          paymentConfirmedByOrganizer: true,
          paymentConfirmedAt: now,
          paymentStatus: "VERIFIED",
          updatedAt: now,
        })
        .where(eq(eventRegistrations.id, reg.id))
        .returning();

      return { submission: updatedSub, registration: updatedReg, idempotent: false };
    });

    if (!txResult.idempotent) {
      await auditLedgerService.logEvent({
        actorId,
        entityType: "manual_payment_submissions",
        entityId: txResult.submission.id,
        action: "PKR_CASH_AT_VENUE_CONFIRMED",
        payload: {
          eventId: event.id,
          registrationId: txResult.registration.id,
          submissionId: txResult.submission.id,
          athleteId: txResult.submission.athleteId,
          amountPkr: txResult.submission.amountPkr,
          collectedBy: actorId,
        },
      });

      await this.safeNotifyAthlete({
        userId: txResult.submission.userId,
        title: "Venue Cash Payment Confirmed",
        content: `Your PKR ${txResult.submission.amountPkr} cash payment for ${event.name} was confirmed at the venue desk. You are cleared to compete.`,
        priority: "MEDIUM",
        groupId: `pkr_cash_confirmed_${txResult.submission.id}`,
        metadata: {
          type: "PAYMENT_VERIFIED",
          paymentStatus: "VERIFIED",
          eventId: event.id,
          registrationId: txResult.registration.id,
          submissionId: txResult.submission.id,
          amountPkr: txResult.submission.amountPkr,
          route: `/tournament/${event.id}/register`,
        },
      });
    }

    return txResult;
  }

  /**
   * Batch-fetches latest manual payment submission per registration ID for enriching
   * athlete/organizer registration payloads truthfully.
   */
  static async getLatestSubmissionsByRegistrationIds(registrationIds: string[]) {
    const map = new Map<string, typeof manualPaymentSubmissions.$inferSelect>();
    if (registrationIds.length === 0) return map;
    const rows = await db
      .select()
      .from(manualPaymentSubmissions)
      .where(inArray(manualPaymentSubmissions.registrationId, registrationIds))
      .orderBy(desc(manualPaymentSubmissions.submittedAt));
    for (const row of rows) {
      if (!map.has(row.registrationId)) {
        map.set(row.registrationId, row);
      }
    }
    return map;
  }

  private static async safeNotifyAthlete(params: {
    userId: string;
    title: string;
    content: string;
    priority: "LOW" | "MEDIUM" | "HIGH" | "CRITICAL";
    groupId: string;
    metadata: Record<string, unknown>;
  }) {
    try {
      const [u] = await db.select().from(users).where(eq(users.id, params.userId)).limit(1);
      if (!u) return;
      await NotificationService.createNotification({
        userId: params.userId,
        title: params.title,
        content: params.content,
        priority: params.priority,
        category: "TOURNAMENT",
        groupId: params.groupId,
        metadata: params.metadata,
      });
    } catch (err) {
      logger.warn({ err, userId: params.userId }, "Non-fatal notification dispatch failure for PKR payment update");
    }
  }
}

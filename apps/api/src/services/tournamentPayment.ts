import { and, desc, eq, inArray, isNull } from "drizzle-orm";
import {
  athleteProfiles,
  eventRegistrations,
  events,
  notifications,
  tournamentPaymentSubmissions,
  users,
} from "@armsphere/db-schema";
import { BadRequestError, ConflictError, ForbiddenError, logger, NotFoundError } from "@armsphere/core";
import { db } from "../config/db.js";
import { auditLedgerService } from "./auditLedger.js";
import { StorageService } from "./storage.js";
import { TournamentService } from "./tournament.js";

const ACTIVE_PAYMENT_STATUSES = ["PENDING_VERIFICATION", "VERIFIED"] as const;
const REVIEWABLE_PAYMENT_STATUSES = ["PENDING_VERIFICATION", "CASH_DUE_AT_VENUE"] as const;
const PAYMENT_METHODS = ["RAAST", "EASYPAISA", "JAZZCASH", "BANK_IBFT", "CASH_AT_VENUE"] as const;

export type TournamentPaymentMethod = (typeof PAYMENT_METHODS)[number];
export type TournamentPaymentDecision = "APPROVE" | "REJECT";

type PaymentConfig = {
  raastId?: string;
  easypaisaNumber?: string;
  jazzcashNumber?: string;
  bankName?: string;
  bankIban?: string;
  accountTitle?: string;
  instructions?: string;
  cashAtVenueEnabled?: boolean;
};

function getStep1Config(event: typeof events.$inferSelect): Record<string, unknown> {
  return event.step1Config && typeof event.step1Config === "object"
    ? event.step1Config as Record<string, unknown>
    : {};
}

function getPaymentConfig(event: typeof events.$inferSelect): PaymentConfig {
  const config = getStep1Config(event).paymentConfig;
  return config && typeof config === "object" ? config as PaymentConfig : {};
}

function getAmountPkr(event: typeof events.$inferSelect): number {
  const config = getStep1Config(event);
  const raw = config.entryFeePkr ?? (event as any).entryFeePkr;
  const fee = typeof raw === "number" ? raw : Number(raw);
  if (Number.isSafeInteger(fee) && fee >= 0) return fee;
  const cents = event.registrationFeeCents ?? 0;
  return cents > 0 ? Math.ceil(cents / 100) : 0;
}

function getEnabledMethods(config: PaymentConfig): TournamentPaymentMethod[] {
  const enabled: TournamentPaymentMethod[] = [];
  if (config.raastId?.trim()) enabled.push("RAAST");
  if (config.easypaisaNumber?.trim()) enabled.push("EASYPAISA");
  if (config.jazzcashNumber?.trim()) enabled.push("JAZZCASH");
  if (config.bankIban?.trim()) enabled.push("BANK_IBFT");
  if (config.cashAtVenueEnabled === true) enabled.push("CASH_AT_VENUE");
  return enabled;
}

function normalizeReference(value: string): string {
  return value.trim().replace(/\s+/g, "").toUpperCase();
}

function isUniqueReferenceError(error: unknown): boolean {
  const candidate = error as { code?: string; constraint?: string; message?: string };
  return candidate?.code === "23505" ||
    candidate?.constraint === "uq_tournament_payment_reference_active" ||
    candidate?.message?.includes("uq_tournament_payment_reference_active") === true;
}

async function loadEvent(eventId: string) {
  const [event] = await db.select().from(events).where(eq(events.id, eventId)).limit(1);
  if (!event) throw new NotFoundError("Tournament event not found.");
  return event;
}

export class TournamentPaymentService {
  static async getPaymentOptions(eventId: string) {
    const event = await loadEvent(eventId);
    const config = getPaymentConfig(event);
    return {
      eventId: event.id,
      amountPkr: getAmountPkr(event),
      methods: getEnabledMethods(config),
      payoutAccounts: {
        raastId: config.raastId ?? null,
        easypaisaNumber: config.easypaisaNumber ?? null,
        jazzcashNumber: config.jazzcashNumber ?? null,
        bankName: config.bankName ?? null,
        bankIban: config.bankIban ?? null,
        accountTitle: config.accountTitle ?? null,
        instructions: config.instructions ?? null,
      },
    };
  }

  static async updatePaymentConfig(
    eventId: string,
    actorId: string,
    patch: Partial<PaymentConfig>,
  ) {
    const event = await loadEvent(eventId);
    await TournamentService.authorizeEventModification(event, actorId, "configure payment accounts for");

    const existing = getPaymentConfig(event);
    const nextConfig: PaymentConfig = { ...existing };
    for (const key of [
      "raastId",
      "easypaisaNumber",
      "jazzcashNumber",
      "bankName",
      "bankIban",
      "accountTitle",
      "instructions",
    ] as const) {
      if (patch[key] !== undefined) {
        nextConfig[key] = patch[key]?.trim() || undefined;
      }
    }
    if (patch.cashAtVenueEnabled !== undefined) {
      nextConfig.cashAtVenueEnabled = patch.cashAtVenueEnabled;
    }

    const step1Config = { ...getStep1Config(event), paymentConfig: nextConfig };
    const [updated] = await db
      .update(events)
      .set({ step1Config, updatedAt: new Date() })
      .where(eq(events.id, eventId))
      .returning();

    return {
      eventId,
      methods: getEnabledMethods(nextConfig),
      payoutAccounts: {
        raastId: nextConfig.raastId ?? null,
        easypaisaNumber: nextConfig.easypaisaNumber ?? null,
        jazzcashNumber: nextConfig.jazzcashNumber ?? null,
        bankName: nextConfig.bankName ?? null,
        bankIban: nextConfig.bankIban ?? null,
        accountTitle: nextConfig.accountTitle ?? null,
        instructions: nextConfig.instructions ?? null,
      },
      updatedAt: updated.updatedAt,
    };
  }

  static async submitPayment(input: {
    eventId: string;
    registrationId: string;
    athleteUserId: string;
    method: TournamentPaymentMethod;
    transactionReference?: string;
    receiptMimeType?: string;
    receiptImageBase64?: string;
  }) {
    const event = await loadEvent(input.eventId);
    const amountPkr = getAmountPkr(event);
    if (amountPkr <= 0) throw new BadRequestError("This event has free entry and does not require payment.");

    const [registration] = await db
      .select()
      .from(eventRegistrations)
      .where(and(eq(eventRegistrations.id, input.registrationId), eq(eventRegistrations.eventId, event.id)))
      .limit(1);
    if (!registration) throw new NotFoundError("Tournament registration not found.");
    const [athlete] = await db
      .select()
      .from(athleteProfiles)
      .where(eq(athleteProfiles.id, registration.athleteId))
      .limit(1);
    if (!athlete || athlete.userId !== input.athleteUserId) {
      throw new ForbiddenError("You can only submit payment for your own tournament registration.");
    }
    if (registration.status !== "PENDING_PAYMENT") {
      throw new ConflictError("This registration is not awaiting payment.");
    }

    const config = getPaymentConfig(event);
    if (!PAYMENT_METHODS.includes(input.method) || !getEnabledMethods(config).includes(input.method)) {
      throw new BadRequestError("The selected payment method is not enabled for this tournament.");
    }

    const isCash = input.method === "CASH_AT_VENUE";
    let transactionReference: string | null = null;
    let uploadedReceipt: { fileKey: string; bucketName: string } | null = null;

    if (!isCash) {
      transactionReference = normalizeReference(input.transactionReference ?? "");
      if (transactionReference.length < 4 || transactionReference.length > 128) {
        throw new BadRequestError("Enter a valid transaction reference between 4 and 128 characters.");
      }
      const base64 = (input.receiptImageBase64 ?? "").replace(/^data:image\/(?:jpeg|jpg|png);base64,/i, "");
      if (!base64 || base64.length > 7_000_000 || !/^[A-Za-z0-9+/]+={0,2}$/.test(base64) || base64.length % 4 !== 0) {
        throw new BadRequestError("Upload a valid JPEG or PNG receipt image under 5 MB.");
      }
      const receiptBuffer = Buffer.from(base64, "base64");
      uploadedReceipt = await StorageService.uploadPrivatePaymentReceipt(
        input.receiptMimeType ?? "",
        receiptBuffer,
      );
    }

    try {
      const organizationFilter = event.organizationId
        ? eq(tournamentPaymentSubmissions.organizationId, event.organizationId)
        : isNull(tournamentPaymentSubmissions.organizationId);
      const registrationPayments = await db
        .select()
        .from(tournamentPaymentSubmissions)
        .where(and(
          eq(tournamentPaymentSubmissions.registrationId, registration.id),
          inArray(tournamentPaymentSubmissions.status, ["PENDING_VERIFICATION", "VERIFIED", "CASH_DUE_AT_VENUE"]),
        ));
      if (registrationPayments.length > 0) {
        throw new ConflictError("A payment submission is already pending or verified for this registration.");
      }

      if (transactionReference) {
        const duplicate = await db
          .select({ id: tournamentPaymentSubmissions.id })
          .from(tournamentPaymentSubmissions)
          .where(and(
            organizationFilter,
            eq(tournamentPaymentSubmissions.method, input.method),
            eq(tournamentPaymentSubmissions.transactionReference, transactionReference),
            inArray(tournamentPaymentSubmissions.status, [...ACTIVE_PAYMENT_STATUSES]),
          ))
          .limit(1);
        if (duplicate.length > 0) {
          throw new ConflictError("This transaction reference has already been submitted for this organization.");
        }
      }

      const [submission] = await db
        .insert(tournamentPaymentSubmissions)
        .values({
          registrationId: registration.id,
          tournamentId: event.id,
          athleteId: athlete.id,
          organizationId: event.organizationId,
          method: input.method,
          amountPkr,
          transactionReference,
          receiptBucket: uploadedReceipt?.bucketName ?? null,
          receiptImageKey: uploadedReceipt?.fileKey ?? null,
          status: isCash ? "CASH_DUE_AT_VENUE" : "PENDING_VERIFICATION",
        })
        .returning();
      return submission;
    } catch (error) {
      if (uploadedReceipt) {
        try {
          await StorageService.deletePrivateObject(uploadedReceipt.bucketName, uploadedReceipt.fileKey);
        } catch (cleanupError) {
          logger.error({ cleanupError, receiptKey: uploadedReceipt.fileKey }, "Failed to clean up an unlinked payment receipt");
        }
      }
      if (isUniqueReferenceError(error)) {
        throw new ConflictError("This transaction reference has already been submitted for this organization.");
      }
      throw error;
    }
  }

  static async getMyPayment(eventId: string, athleteUserId: string) {
    const event = await loadEvent(eventId);
    const [athlete] = await db.select().from(athleteProfiles).where(eq(athleteProfiles.userId, athleteUserId)).limit(1);
    if (!athlete) throw new NotFoundError("Athlete profile not found.");
    const [registration] = await db
      .select()
      .from(eventRegistrations)
      .where(and(eq(eventRegistrations.eventId, event.id), eq(eventRegistrations.athleteId, athlete.id)))
      .orderBy(desc(eventRegistrations.createdAt))
      .limit(1);
    if (!registration) throw new NotFoundError("Tournament registration not found.");
    const [payment] = await db
      .select()
      .from(tournamentPaymentSubmissions)
      .where(eq(tournamentPaymentSubmissions.registrationId, registration.id))
      .orderBy(desc(tournamentPaymentSubmissions.createdAt))
      .limit(1);
    return payment ?? {
      eventId: event.id,
      registrationId: registration.id,
      amountPkr: getAmountPkr(event),
      status: "UNPAID",
      method: null,
      transactionReference: null,
    };
  }

  static async listEventPayments(eventId: string, actorId: string) {
    const event = await loadEvent(eventId);
    await TournamentService.authorizeEventModification(event, actorId, "review tournament payments for");
    const paymentsForEvent = await db
      .select()
      .from(tournamentPaymentSubmissions)
      .where(eq(tournamentPaymentSubmissions.tournamentId, event.id))
      .orderBy(desc(tournamentPaymentSubmissions.createdAt));
    if (paymentsForEvent.length === 0) return [];

    const registrationIds = [...new Set(paymentsForEvent.map((payment) => payment.registrationId))];
    const registrations = await db.select().from(eventRegistrations).where(inArray(eventRegistrations.id, registrationIds));
    const athleteIds = [...new Set(paymentsForEvent.map((payment) => payment.athleteId))];
    const athletes = await db.select().from(athleteProfiles).where(inArray(athleteProfiles.id, athleteIds));
    const usersById = await db
      .select({ id: users.id, fullName: users.fullName })
      .from(users)
      .where(inArray(users.id, athletes.map((athlete) => athlete.userId)));
    const registrationById = new Map(registrations.map((registration) => [registration.id, registration]));
    const athleteById = new Map(athletes.map((athlete) => [athlete.id, athlete]));
    const userById = new Map(usersById.map((user) => [user.id, user]));

    return Promise.all(paymentsForEvent.map(async (payment) => {
      const registration = registrationById.get(payment.registrationId);
      const athlete = athleteById.get(payment.athleteId);
      const user = athlete ? userById.get(athlete.userId) : undefined;
      const preview = payment.receiptBucket && payment.receiptImageKey
        ? await StorageService.generateShortLivedIdentityImageUrl(payment.receiptBucket, payment.receiptImageKey, 120)
        : null;
      return {
        ...payment,
        athleteName: registration?.athleteFullName || athlete?.displayName || user?.fullName || "Athlete",
        division: registration?.division ?? null,
        weightClass: registration?.weightClass ?? null,
        arm: registration?.arm ?? null,
        receiptPreviewUrl: preview?.signedUrl ?? null,
        receiptPreviewExpiresAt: preview?.expiresAt ?? null,
      };
    }));
  }

  static async reviewPayment(input: {
    eventId: string;
    paymentId: string;
    actorId: string;
    decision: TournamentPaymentDecision;
    reason?: string;
  }) {
    const event = await loadEvent(input.eventId);
    await TournamentService.authorizeEventModification(event, input.actorId, "review tournament payments for");
    const reason = input.reason?.trim() ?? "";
    if (input.decision === "REJECT" && !reason) {
      throw new BadRequestError("A reason is required when rejecting a payment.");
    }

    return db.transaction(async (tx) => {
      const [payment] = await tx
        .select()
        .from(tournamentPaymentSubmissions)
        .where(and(
          eq(tournamentPaymentSubmissions.id, input.paymentId),
          eq(tournamentPaymentSubmissions.tournamentId, event.id),
        ))
        .limit(1);
      if (!payment) throw new NotFoundError("Payment submission not found.");
      if (!REVIEWABLE_PAYMENT_STATUSES.includes(payment.status as (typeof REVIEWABLE_PAYMENT_STATUSES)[number])) {
        throw new ConflictError("This payment has already been reviewed.");
      }

      const [actor] = await tx.select({ id: users.id }).from(users).where(eq(users.id, input.actorId)).limit(1);
      const nextStatus = input.decision === "APPROVE" ? "VERIFIED" : "REJECTED";
      const reviewedAt = new Date();
      const [reviewed] = await tx
        .update(tournamentPaymentSubmissions)
        .set({
          status: nextStatus,
          reviewedByUserId: actor?.id ?? null,
          reviewNotes: reason || null,
          reviewedAt,
          updatedAt: reviewedAt,
        })
        .where(and(
          eq(tournamentPaymentSubmissions.id, payment.id),
          inArray(tournamentPaymentSubmissions.status, [...REVIEWABLE_PAYMENT_STATUSES]),
        ))
        .returning();
      if (!reviewed) throw new ConflictError("This payment has already been reviewed.");

      const [registration] = await tx
        .select()
        .from(eventRegistrations)
        .where(eq(eventRegistrations.id, payment.registrationId))
        .limit(1);
      if (!registration) throw new NotFoundError("Tournament registration not found.");

      if (input.decision === "APPROVE") {
        const [updatedRegistration] = await tx
          .update(eventRegistrations)
          .set({
            status: "PENDING",
            paymentConfirmedByOrganizer: true,
            paymentConfirmedAt: reviewedAt,
            updatedAt: reviewedAt,
          })
          .where(and(
            eq(eventRegistrations.id, registration.id),
            eq(eventRegistrations.status, "PENDING_PAYMENT"),
          ))
          .returning();
        if (!updatedRegistration) {
          throw new ConflictError("The registration is no longer awaiting payment.");
        }
      }

      await auditLedgerService.logEvent({
        actorId: actor?.id ?? null,
        entityType: "tournament_payment_submissions",
        entityId: payment.id,
        action: input.decision === "APPROVE" ? "PAYMENT_VERIFIED" : "PAYMENT_REJECTED",
        payload: {
          eventId: event.id,
          registrationId: payment.registrationId,
          athleteId: payment.athleteId,
          organizationId: payment.organizationId,
          reviewedByOrganizationId: actor ? null : input.actorId,
          method: payment.method,
          amountPkr: payment.amountPkr,
          transactionReference: payment.transactionReference,
          reason: reason || null,
          reviewedAt: reviewedAt.toISOString(),
        },
      }, { database: tx, throwOnError: true });

      const [athlete] = await tx.select().from(athleteProfiles).where(eq(athleteProfiles.id, payment.athleteId)).limit(1);
      if (athlete?.userId) {
        await tx.insert(notifications).values({
          userId: athlete.userId,
          category: "TOURNAMENT",
          priority: "HIGH",
          status: "UNREAD",
          title: input.decision === "APPROVE" ? "Tournament payment verified" : "Tournament payment needs attention",
          content: input.decision === "APPROVE"
            ? `Your PKR ${payment.amountPkr} tournament payment has been verified.`
            : `Your tournament payment was rejected: ${reason}`,
          metadata: { eventId: event.id, registrationId: payment.registrationId, paymentId: payment.id },
        });
      }

      return reviewed;
    });
  }
}

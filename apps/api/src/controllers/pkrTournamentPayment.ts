import { Request, Response, NextFunction } from "express";
import { and, desc, eq, inArray } from "drizzle-orm";
import { z } from "zod";
import {
  BadRequestError,
  ConflictError,
  ForbiddenError,
  NotFoundError,
  UnauthorizedError,
} from "@armsphere/core";
import { UserRole } from "@armsphere/types";
import {
  athleteProfiles,
  eventRegistrations,
  events,
  manualPaymentSubmissions,
  organizations,
  users,
} from "@armsphere/db-schema";
import { db } from "../config/db.js";
import { TournamentService } from "../services/tournament.js";
import { StorageService } from "../services/storage.js";
import { uuidString } from "../utils/validators.js";
import { rootDbError } from "../utils/dbErrors.js";

const PKR_PAYMENT_METHODS = [
  "RAAST",
  "EASYPAISA",
  "JAZZCASH",
  "BANK_IBFT",
  "CASH_AT_VENUE",
] as const;

type PkrPaymentMethod = (typeof PKR_PAYMENT_METHODS)[number];

const PKR_SUBMISSION_STATUSES = [
  "PENDING_VERIFICATION",
  "CASH_DUE_AT_VENUE",
  "VERIFIED",
  "REJECTED",
] as const;

const accountDetailSchema = z
  .object({
    enabled: z.boolean().optional(),
    accountTitle: z.string().trim().max(160).optional(),
    accountNumber: z.string().trim().max(80).optional(),
    iban: z.string().trim().max(64).optional(),
    raastId: z.string().trim().max(80).optional(),
    bankName: z.string().trim().max(120).optional(),
    branchName: z.string().trim().max(120).optional(),
    instructions: z.string().trim().max(500).optional(),
  })
  .strict();

const pkrPaymentConfigSchema = z
  .object({
    enabled: z.boolean().optional(),
    entryFeePkr: z.number().int().min(0).max(5_000_000).optional(),
    currency: z.literal("PKR").optional(),
    enabledMethods: z.array(z.enum(PKR_PAYMENT_METHODS)).optional(),
    requireReceiptImage: z.boolean().optional(),
    allowCashAtVenue: z.boolean().optional(),
    instructions: z.string().trim().max(1000).optional(),
    notes: z.string().trim().max(1000).optional(),
    raast: accountDetailSchema.optional(),
    easypaisa: accountDetailSchema.optional(),
    jazzcash: accountDetailSchema.optional(),
    bankIbft: accountDetailSchema.optional(),
    cashAtVenue: z
      .object({
        enabled: z.boolean().optional(),
        instructions: z.string().trim().max(500).optional(),
      })
      .strict()
      .optional(),
  });

const submitManualPaymentSchema = z.object({
  registrationId: uuidString("Invalid registration ID"),
  paymentMethod: z.enum(PKR_PAYMENT_METHODS),
  transactionReference: z.string().trim().max(160).optional(),
  receiptImageBase64: z.string().trim().max(8_000_000).optional(),
  receiptMimeType: z.string().trim().max(64).optional(),
  receiptFileName: z.string().trim().max(255).optional(),
  athleteNote: z.string().trim().max(500).optional(),
});

const reviewSubmissionSchema = z.object({
  decision: z.enum(["APPROVE", "VERIFY", "REJECT"]),
  rejectionReason: z.string().trim().max(500).optional(),
  expectedVersion: z.number().int().min(0).optional(),
});

const confirmCashSchema = z.object({
  expectedVersion: z.number().int().min(0).optional(),
});

const eventIdSchema = uuidString("Invalid event ID");
const orgIdSchema = uuidString("Invalid organization ID");
const submissionIdSchema = uuidString("Invalid payment submission ID");

function requireAuthUser(req: Request) {
  if (!req.user?.id) {
    throw new UnauthorizedError("Authentication is required.");
  }
  return req.user;
}

function asConfigRecord(value: unknown): Record<string, any> | null {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    return null;
  }
  return value as Record<string, any>;
}

function resolveEnabledMethods(config: Record<string, any> | null): PkrPaymentMethod[] {
  if (!config) {
    return ["CASH_AT_VENUE"];
  }
  if (Array.isArray(config.enabledMethods) && config.enabledMethods.length > 0) {
    const valid = config.enabledMethods.filter((m: unknown): m is PkrPaymentMethod =>
      typeof m === "string" && (PKR_PAYMENT_METHODS as readonly string[]).includes(m)
    );
    if (valid.length > 0) {
      return valid;
    }
  }
  const inferred: PkrPaymentMethod[] = [];
  if (config.raast?.enabled) inferred.push("RAAST");
  if (config.easypaisa?.enabled) inferred.push("EASYPAISA");
  if (config.jazzcash?.enabled) inferred.push("JAZZCASH");
  if (config.bankIbft?.enabled) inferred.push("BANK_IBFT");
  if (config.cashAtVenue?.enabled || config.allowCashAtVenue) inferred.push("CASH_AT_VENUE");
  return inferred.length > 0 ? inferred : ["CASH_AT_VENUE"];
}

function resolveEventEntryFeePkr(event: typeof events.$inferSelect, effectiveConfig: Record<string, any> | null): number {
  if (typeof event.entryFeePkr === "number" && Number.isFinite(event.entryFeePkr)) {
    return Math.max(0, Math.round(event.entryFeePkr));
  }
  if (typeof effectiveConfig?.entryFeePkr === "number" && Number.isFinite(effectiveConfig.entryFeePkr)) {
    return Math.max(0, Math.round(effectiveConfig.entryFeePkr));
  }
  if (typeof event.registrationFeeCents === "number" && Number.isFinite(event.registrationFeeCents)) {
    return Math.max(0, Math.round(event.registrationFeeCents / 100));
  }
  return 0;
}

function normalizeReference(raw?: string): string | null {
  if (!raw) return null;
  const cleaned = raw.trim().toUpperCase().replace(/[\s-]+/g, "");
  return cleaned.length > 0 ? cleaned.slice(0, 160) : null;
}

function decodeBase64Receipt(base64Input: string, fallbackMime?: string): { buffer: Buffer; mimeType: string } {
  const dataUriMatch = /^data:([a-zA-Z0-9/+.-]+);base64,(.+)$/s.exec(base64Input);
  const rawBase64 = dataUriMatch ? dataUriMatch[2] : base64Input;
  const detectedMime = dataUriMatch ? dataUriMatch[1] : fallbackMime || "image/jpeg";
  const cleanedBase64 = rawBase64.replace(/\s+/g, "");
  if (!/^[A-Za-z0-9+/=]+$/.test(cleanedBase64)) {
    throw new BadRequestError("Payment receipt image must be valid base64 data.");
  }
  const buffer = Buffer.from(cleanedBase64, "base64");
  return { buffer, mimeType: detectedMime };
}

async function loadEventAndOrgConfig(eventId: string) {
  const [event] = await db.select().from(events).where(eq(events.id, eventId)).limit(1);
  if (!event) {
    throw new NotFoundError("Tournament event not found.");
  }

  let org: typeof organizations.$inferSelect | null = null;
  if (event.organizationId) {
    const [foundOrg] = await db
      .select()
      .from(organizations)
      .where(eq(organizations.id, event.organizationId))
      .limit(1);
    org = foundOrg ?? null;
  }

  const orgConfig = asConfigRecord(org?.pkrPaymentConfig);
  const eventConfig = asConfigRecord(event.pkrPaymentConfig);
  const effectiveConfig =
    orgConfig || eventConfig
      ? {
          ...(orgConfig ?? {}),
          ...(eventConfig ?? {}),
        }
      : null;

  return { event, org, orgConfig, eventConfig, effectiveConfig };
}

async function authorizeOrganizationConfigAccess(orgId: string, actorId: string, actorOrgId?: string) {
  if (actorId === orgId || (actorOrgId && actorOrgId === orgId)) {
    return;
  }

  const [dbActor] = await db.select().from(users).where(eq(users.id, actorId)).limit(1);
  if (!dbActor || (dbActor as any).isActive === false) {
    throw new ForbiddenError("You do not have permission to update organization payment configuration.");
  }

  const canonicalRole = (dbActor as any).role as string;
  if (canonicalRole === UserRole.SYSTEM_ADMIN || canonicalRole === UserRole.NATIONAL_DIRECTOR) {
    return;
  }

  throw new ForbiddenError("You do not have permission to update organization payment configuration.");
}

export class PkrTournamentPaymentController {
  /**
   * GET /tournaments/events/:id/payment-config
   */
  static async getOrganizerPaymentConfig(req: Request, res: Response, next: NextFunction) {
    try {
      const user = requireAuthUser(req);
      const eventId = eventIdSchema.parse(req.params.id);
      const { event, orgConfig, eventConfig, effectiveConfig } = await loadEventAndOrgConfig(eventId);

      await TournamentService.authorizeEventModification(event, user.id, "view payment config");

      const entryFeePkr = resolveEventEntryFeePkr(event, effectiveConfig);
      const enabledMethods = resolveEnabledMethods(effectiveConfig);

      res.json({
        success: true,
        data: {
          eventId: event.id,
          organizationId: event.organizationId ?? null,
          entryFeePkr,
          currency: "PKR",
          paymentMethod: event.paymentMethod,
          enabledMethods,
          eventConfig,
          organizationConfig: orgConfig,
          effectiveConfig: {
            ...(effectiveConfig ?? {}),
            entryFeePkr,
            currency: "PKR",
            enabledMethods,
          },
        },
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * PUT /tournaments/events/:id/payment-config
   */
  static async updateOrganizerPaymentConfig(req: Request, res: Response, next: NextFunction) {
    try {
      const user = requireAuthUser(req);
      const eventId = eventIdSchema.parse(req.params.id);
      const parsedConfig = pkrPaymentConfigSchema.parse(req.body ?? {});
      const { event } = await loadEventAndOrgConfig(eventId);

      await TournamentService.authorizeEventModification(event, user.id, "update payment config");

      const nextEntryFeePkr =
        typeof parsedConfig.entryFeePkr === "number"
          ? parsedConfig.entryFeePkr
          : event.entryFeePkr ?? 0;

      const mergedConfig = {
        ...(asConfigRecord(event.pkrPaymentConfig) ?? {}),
        ...parsedConfig,
        entryFeePkr: nextEntryFeePkr,
        currency: "PKR",
      };

      const [updated] = await db
        .update(events)
        .set({
          pkrPaymentConfig: mergedConfig,
          entryFeePkr: nextEntryFeePkr,
          registrationFeeCents: nextEntryFeePkr * 100,
          paymentMethod: nextEntryFeePkr > 0 ? "PKR_MANUAL" : event.paymentMethod,
          updatedAt: new Date(),
        })
        .where(eq(events.id, eventId))
        .returning();

      res.json({
        success: true,
        data: {
          eventId: updated.id,
          entryFeePkr: updated.entryFeePkr ?? nextEntryFeePkr,
          currency: "PKR",
          paymentMethod: updated.paymentMethod,
          enabledMethods: resolveEnabledMethods(mergedConfig),
          effectiveConfig: mergedConfig,
        },
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * PUT /tournaments/organizations/:orgId/payment-config
   */
  static async updateOrganizationPaymentConfig(req: Request, res: Response, next: NextFunction) {
    try {
      const user = requireAuthUser(req);
      const orgId = orgIdSchema.parse(req.params.orgId);
      const parsedConfig = pkrPaymentConfigSchema.parse(req.body ?? {});

      await authorizeOrganizationConfigAccess(orgId, user.id, user.orgId);

      const [existingOrg] = await db
        .select()
        .from(organizations)
        .where(eq(organizations.id, orgId))
        .limit(1);

      if (!existingOrg) {
        throw new NotFoundError("Organization not found.");
      }

      const mergedConfig = {
        ...(asConfigRecord(existingOrg.pkrPaymentConfig) ?? {}),
        ...parsedConfig,
        currency: "PKR",
      };

      const [updated] = await db
        .update(organizations)
        .set({
          pkrPaymentConfig: mergedConfig,
          updatedAt: new Date(),
        })
        .where(eq(organizations.id, orgId))
        .returning();

      res.json({
        success: true,
        data: {
          organizationId: updated.id,
          currency: "PKR",
          enabledMethods: resolveEnabledMethods(mergedConfig),
          organizationConfig: mergedConfig,
        },
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * GET /tournaments/events/:id/payment-options
   */
  static async getAthletePaymentOptions(req: Request, res: Response, next: NextFunction) {
    try {
      const user = requireAuthUser(req);
      const eventId = eventIdSchema.parse(req.params.id);
      const { event, effectiveConfig } = await loadEventAndOrgConfig(eventId);

      const entryFeePkr = resolveEventEntryFeePkr(event, effectiveConfig);
      const enabledMethods = resolveEnabledMethods(effectiveConfig);

      const [profile] = await db
        .select()
        .from(athleteProfiles)
        .where(eq(athleteProfiles.userId, user.id))
        .limit(1);

      let registration: typeof eventRegistrations.$inferSelect | null = null;
      let latestSubmission: typeof manualPaymentSubmissions.$inferSelect | null = null;

      if (profile) {
        const [foundReg] = await db
          .select()
          .from(eventRegistrations)
          .where(
            and(
              eq(eventRegistrations.eventId, eventId),
              eq(eventRegistrations.athleteId, profile.id)
            )
          )
          .orderBy(desc(eventRegistrations.createdAt))
          .limit(1);
        registration = foundReg ?? null;

        if (registration) {
          const [foundSub] = await db
            .select()
            .from(manualPaymentSubmissions)
            .where(eq(manualPaymentSubmissions.registrationId, registration.id))
            .orderBy(desc(manualPaymentSubmissions.submittedAt))
            .limit(1);
          latestSubmission = foundSub ?? null;
        }
      }

      res.json({
        success: true,
        data: {
          eventId: event.id,
          entryFeePkr,
          currency: "PKR",
          paymentRequired: entryFeePkr > 0,
          enabledMethods,
          paymentConfig: {
            ...(effectiveConfig ?? {}),
            entryFeePkr,
            currency: "PKR",
            enabledMethods,
          },
          registration,
          latestSubmission,
        },
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /tournaments/events/:id/payments/submit
   */
  static async submitManualPayment(req: Request, res: Response, next: NextFunction) {
    let uploadedReceipt: { bucketName: string; fileKey: string } | null = null;

    try {
      const user = requireAuthUser(req);
      const eventId = eventIdSchema.parse(req.params.id);
      const input = submitManualPaymentSchema.parse(req.body ?? {});

      const { event, effectiveConfig } = await loadEventAndOrgConfig(eventId);
      const entryFeePkr = resolveEventEntryFeePkr(event, effectiveConfig);
      if (entryFeePkr <= 0) {
        throw new BadRequestError("This tournament does not require a PKR entry fee payment.");
      }

      const enabledMethods = resolveEnabledMethods(effectiveConfig);
      if (!enabledMethods.includes(input.paymentMethod)) {
        throw new BadRequestError(
          `Payment method '${input.paymentMethod}' is not enabled for this tournament.`
        );
      }

      const [registration] = await db
        .select()
        .from(eventRegistrations)
        .where(
          and(
            eq(eventRegistrations.id, input.registrationId),
            eq(eventRegistrations.eventId, eventId)
          )
        )
        .limit(1);

      if (!registration) {
        throw new NotFoundError("Event registration not found.");
      }

      const [profile] = await db
        .select()
        .from(athleteProfiles)
        .where(eq(athleteProfiles.id, registration.athleteId))
        .limit(1);

      if (!profile || profile.userId !== user.id) {
        throw new ForbiddenError("You can only submit payment proof for your own registration.");
      }

      const isCash = input.paymentMethod === "CASH_AT_VENUE";
      const normalizedRef = isCash ? null : normalizeReference(input.transactionReference);
      if (!isCash && !normalizedRef) {
        throw new BadRequestError(
          "A transaction reference / TID is required for electronic PKR transfers."
        );
      }

      let receiptMeta: {
        bucketName: string;
        fileKey: string;
        mimeType: string;
        sizeBytes: number;
        sha256Hash: string;
      } | null = null;

      if (!isCash && input.receiptImageBase64) {
        const decoded = decodeBase64Receipt(input.receiptImageBase64, input.receiptMimeType);
        receiptMeta = await StorageService.uploadPrivatePaymentReceiptImage(
          eventId,
          registration.id,
          decoded.mimeType,
          decoded.buffer
        );
        uploadedReceipt = {
          bucketName: receiptMeta.bucketName,
          fileKey: receiptMeta.fileKey,
        };
      } else if (!isCash && effectiveConfig?.requireReceiptImage === true) {
        throw new BadRequestError("A receipt screenshot or photo is required for this event.");
      }

      const nextStatus = isCash ? "CASH_DUE_AT_VENUE" : "PENDING_VERIFICATION";
      const scopeKey = event.organizationId ? `org:${event.organizationId}` : `event:${event.id}`;

      const [submission] = await db
        .insert(manualPaymentSubmissions)
        .values({
          eventId: event.id,
          organizationId: event.organizationId ?? null,
          scopeKey,
          registrationId: registration.id,
          athleteId: registration.athleteId,
          userId: user.id,
          paymentMethod: input.paymentMethod,
          amountPkr: entryFeePkr,
          currency: "PKR",
          rawReference: isCash ? null : input.transactionReference?.trim() ?? null,
          normalizedReference: normalizedRef,
          receiptBucket: receiptMeta?.bucketName ?? null,
          receiptFileKey: receiptMeta?.fileKey ?? null,
          receiptMimeType: receiptMeta?.mimeType ?? null,
          receiptSizeBytes: receiptMeta?.sizeBytes ?? null,
          receiptSha256: receiptMeta?.sha256Hash ?? null,
          status: nextStatus,
        })
        .returning();

      await db
        .update(eventRegistrations)
        .set({
          paymentStatus: nextStatus,
          paymentAmountPkr: entryFeePkr,
          updatedAt: new Date(),
        })
        .where(eq(eventRegistrations.id, registration.id));

      res.status(201).json({
        success: true,
        data: {
          submission,
          paymentStatus: submission.status,
          amountPkr: submission.amountPkr,
        },
      });
    } catch (error) {
      if (uploadedReceipt) {
        await StorageService.deletePrivateObject(
          uploadedReceipt.bucketName,
          uploadedReceipt.fileKey
        ).catch(() => {});
      }

      const dbErr = rootDbError(error);
      if (dbErr.code === "23505") {
        const constraint = String(dbErr.constraint || dbErr.message || "");
        if (constraint.includes("active_ref")) {
          return next(
            new ConflictError("This transaction reference has already been submitted.")
          );
        }
        return next(
          new ConflictError("An active or verified payment submission already exists for this registration.")
        );
      }
      next(error);
    }
  }

  /**
   * GET /tournaments/events/:id/payments
   */
  static async listEventPayments(req: Request, res: Response, next: NextFunction) {
    try {
      const user = requireAuthUser(req);
      const eventId = eventIdSchema.parse(req.params.id);
      const { event } = await loadEventAndOrgConfig(eventId);

      await TournamentService.authorizeEventModification(event, user.id, "list event payments");

      const statusParam = typeof req.query.status === "string" ? req.query.status.trim().toUpperCase() : undefined;
      if (
        statusParam &&
        statusParam !== "ALL" &&
        !(PKR_SUBMISSION_STATUSES as readonly string[]).includes(statusParam)
      ) {
        throw new BadRequestError("Invalid payment submission status filter.");
      }

      const whereClause =
        statusParam && statusParam !== "ALL"
          ? and(
              eq(manualPaymentSubmissions.eventId, eventId),
              eq(manualPaymentSubmissions.status, statusParam)
            )
          : eq(manualPaymentSubmissions.eventId, eventId);

      const submissions = await db
        .select()
        .from(manualPaymentSubmissions)
        .where(whereClause)
        .orderBy(desc(manualPaymentSubmissions.submittedAt));

      const regIds = [...new Set(submissions.map((s) => s.registrationId))];
      const regById = new Map<string, typeof eventRegistrations.$inferSelect>();
      if (regIds.length > 0) {
        const regRows = await db
          .select()
          .from(eventRegistrations)
          .where(inArray(eventRegistrations.id, regIds));
        for (const r of regRows) {
          regById.set(r.id, r);
        }
      }

      const enriched = submissions.map((s) => {
        const reg = regById.get(s.registrationId);
        return {
          ...s,
          hasReceipt: Boolean(s.receiptBucket && s.receiptFileKey),
          athleteName: reg?.athleteFullName ?? null,
          division: reg?.division ?? null,
          weightClass: reg?.weightClass ?? null,
          arm: reg?.arm ?? null,
        };
      });

      res.json({
        success: true,
        data: {
          eventId,
          submissions: enriched,
          counts: {
            total: enriched.length,
            pendingVerification: enriched.filter((s) => s.status === "PENDING_VERIFICATION").length,
            cashDueAtVenue: enriched.filter((s) => s.status === "CASH_DUE_AT_VENUE").length,
            verified: enriched.filter((s) => s.status === "VERIFIED").length,
            rejected: enriched.filter((s) => s.status === "REJECTED").length,
          },
        },
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * GET /tournaments/payments/:submissionId/receipt-url
   */
  static async getReceiptPreviewUrl(req: Request, res: Response, next: NextFunction) {
    try {
      const user = requireAuthUser(req);
      const submissionId = submissionIdSchema.parse(req.params.submissionId);

      const [submission] = await db
        .select()
        .from(manualPaymentSubmissions)
        .where(eq(manualPaymentSubmissions.id, submissionId))
        .limit(1);

      if (!submission) {
        throw new NotFoundError("Payment submission not found.");
      }

      if (submission.userId !== user.id) {
        const { event } = await loadEventAndOrgConfig(submission.eventId);
        await TournamentService.authorizeEventModification(event, user.id, "inspect payment receipt");
      }

      if (!submission.receiptBucket || !submission.receiptFileKey) {
        throw new NotFoundError("No receipt image was uploaded for this payment submission.");
      }

      const signed = await StorageService.generateShortLivedPaymentReceiptUrl(
        submission.receiptBucket,
        submission.receiptFileKey,
        180
      );

      res.json({
        success: true,
        data: {
          submissionId: submission.id,
          ...signed,
        },
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /tournaments/payments/:submissionId/review
   */
  static async reviewPaymentSubmission(req: Request, res: Response, next: NextFunction) {
    try {
      const user = requireAuthUser(req);
      const submissionId = submissionIdSchema.parse(req.params.submissionId);
      const input = reviewSubmissionSchema.parse(req.body ?? {});

      const [submission] = await db
        .select()
        .from(manualPaymentSubmissions)
        .where(eq(manualPaymentSubmissions.id, submissionId))
        .limit(1);

      if (!submission) {
        throw new NotFoundError("Payment submission not found.");
      }

      const { event } = await loadEventAndOrgConfig(submission.eventId);
      await TournamentService.authorizeEventModification(event, user.id, "review payment submission");

      if (
        typeof input.expectedVersion === "number" &&
        submission.reviewVersion !== input.expectedVersion
      ) {
        throw new ConflictError(
          "Payment submission was already updated by another operator. Please refresh."
        );
      }

      if (submission.status !== "PENDING_VERIFICATION") {
        throw new ConflictError(
          `Payment submission in status '${submission.status}' cannot be reviewed.`
        );
      }

      const isApprove = input.decision === "APPROVE" || input.decision === "VERIFY";
      if (!isApprove && (!input.rejectionReason || input.rejectionReason.trim().length < 3)) {
        throw new BadRequestError("A rejection reason of at least 3 characters is required.");
      }

      const now = new Date();
      const nextStatus = isApprove ? "VERIFIED" : "REJECTED";

      const [updated] = await db
        .update(manualPaymentSubmissions)
        .set({
          status: nextStatus,
          rejectionReason: isApprove ? null : input.rejectionReason!.trim(),
          reviewedByUserId: user.id,
          reviewedAt: now,
          reviewVersion: (submission.reviewVersion ?? 0) + 1,
          updatedAt: now,
        })
        .where(
          and(
            eq(manualPaymentSubmissions.id, submission.id),
            eq(manualPaymentSubmissions.reviewVersion, submission.reviewVersion ?? 0)
          )
        )
        .returning();

      if (!updated) {
        throw new ConflictError(
          "Payment submission was modified concurrently. Please refresh and retry."
        );
      }

      await db
        .update(eventRegistrations)
        .set({
          paymentConfirmedByOrganizer: isApprove,
          paymentConfirmedAt: isApprove ? now : null,
          paymentStatus: nextStatus,
          paymentAmountPkr: submission.amountPkr,
          updatedAt: now,
        })
        .where(eq(eventRegistrations.id, submission.registrationId));

      res.json({
        success: true,
        data: {
          submission: updated,
          paymentStatus: updated.status,
        },
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /tournaments/payments/:submissionId/confirm-cash
   */
  static async confirmCashAtVenue(req: Request, res: Response, next: NextFunction) {
    try {
      const user = requireAuthUser(req);
      const submissionId = submissionIdSchema.parse(req.params.submissionId);
      const input = confirmCashSchema.parse(req.body ?? {});

      const [submission] = await db
        .select()
        .from(manualPaymentSubmissions)
        .where(eq(manualPaymentSubmissions.id, submissionId))
        .limit(1);

      if (!submission) {
        throw new NotFoundError("Payment submission not found.");
      }

      const { event } = await loadEventAndOrgConfig(submission.eventId);
      await TournamentService.authorizeEventModification(event, user.id, "confirm cash payment");

      if (submission.paymentMethod !== "CASH_AT_VENUE") {
        throw new BadRequestError("Only CASH_AT_VENUE submissions can be confirmed at check-in.");
      }

      if (
        typeof input.expectedVersion === "number" &&
        submission.reviewVersion !== input.expectedVersion
      ) {
        throw new ConflictError(
          "Payment submission was already updated by another operator. Please refresh."
        );
      }

      if (submission.status !== "CASH_DUE_AT_VENUE") {
        throw new ConflictError(
          `Cash payment submission in status '${submission.status}' cannot be confirmed.`
        );
      }

      const now = new Date();
      const [updated] = await db
        .update(manualPaymentSubmissions)
        .set({
          status: "VERIFIED",
          cashCollectedByUserId: user.id,
          cashCollectedAt: now,
          reviewedByUserId: user.id,
          reviewedAt: now,
          reviewVersion: (submission.reviewVersion ?? 0) + 1,
          updatedAt: now,
        })
        .where(
          and(
            eq(manualPaymentSubmissions.id, submission.id),
            eq(manualPaymentSubmissions.reviewVersion, submission.reviewVersion ?? 0)
          )
        )
        .returning();

      if (!updated) {
        throw new ConflictError(
          "Cash payment submission was modified concurrently. Please refresh and retry."
        );
      }

      await db
        .update(eventRegistrations)
        .set({
          paymentConfirmedByOrganizer: true,
          paymentConfirmedAt: now,
          paymentStatus: "VERIFIED",
          paymentAmountPkr: submission.amountPkr,
          updatedAt: now,
        })
        .where(eq(eventRegistrations.id, submission.registrationId));

      res.json({
        success: true,
        data: {
          submission: updated,
          paymentStatus: updated.status,
        },
      });
    } catch (error) {
      next(error);
    }
  }
}

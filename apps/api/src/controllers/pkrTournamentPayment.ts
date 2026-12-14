import { Request, Response, NextFunction } from "express";
import { z } from "zod";
import { uuidString } from '../utils/validators.js';
import { BadRequestError } from "@armsphere/core";
import { PkrTournamentPaymentService } from "../services/pkrTournamentPayment.js";

const uuidParamSchema = uuidString("Invalid identifier");

const pkrPaymentConfigSchema = z.object({
  entryFeePkr: z.number().int().min(0).max(5000000).optional(),
  raastId: z.string().max(120).nullable().optional(),
  easypaisaNumber: z.string().max(40).nullable().optional(),
  jazzcashNumber: z.string().max(40).nullable().optional(),
  bankName: z.string().max(120).nullable().optional(),
  bankIban: z.string().max(64).nullable().optional(),
  bankAccountTitle: z.string().max(140).nullable().optional(),
  paymentInstructions: z.string().max(1000).nullable().optional(),
  allowCashAtVenue: z.boolean().optional(),
});

const submitPaymentSchema = z.object({
  registrationId: uuidString("Registration ID must be a valid UUID"),
  paymentMethod: z.enum([
    "RAAST",
    "EASYPAISA",
    "JAZZCASH",
    "BANK_IBFT",
    "CASH_AT_VENUE",
  ]),
  amountPkr: z.number().int().positive().optional(),
  reference: z.string().max(160).optional(),
  transactionReference: z.string().max(160).optional(),
  receiptImageBase64: z.string().optional(),
  receiptMimeType: z.string().max(64).optional(),
  receiptFileName: z.string().max(255).optional(),
  athleteNote: z.string().max(500).optional(),
});

const reviewSubmissionSchema = z.object({
  decision: z.enum(["APPROVE", "REJECT"]),
  rejectionReason: z.string().max(600).optional(),
  expectedReviewVersion: z.number().int().min(0).optional(),
  expectedVersion: z.number().int().min(0).optional(),
});

export class PkrTournamentPaymentController {
  static async getOrganizerPaymentConfig(req: Request, res: Response, next: NextFunction) {
    try {
      const eventId = uuidParamSchema.parse(req.params.id);
      const data = await PkrTournamentPaymentService.getEventPaymentConfigForOrganizer(
        eventId,
        req.user!.id
      );
      res.json({ data });
    } catch (error) {
      next(error);
    }
  }

  static async updateOrganizerPaymentConfig(req: Request, res: Response, next: NextFunction) {
    try {
      const eventId = uuidParamSchema.parse(req.params.id);
      const parsed = pkrPaymentConfigSchema.safeParse(req.body);
      if (!parsed.success) {
        throw new BadRequestError("Invalid PKR payment configuration payload.", {
          code: "INVALID_PAYMENT_CONFIG",
          details: { issues: parsed.error.issues },
        });
      }
      const data = await PkrTournamentPaymentService.updateEventPaymentConfig(
        eventId,
        req.user!.id,
        parsed.data
      );
      res.json({ data });
    } catch (error) {
      next(error);
    }
  }

  static async updateOrganizationPaymentConfig(req: Request, res: Response, next: NextFunction) {
    try {
      const orgId = uuidParamSchema.parse(req.params.orgId);
      const parsed = pkrPaymentConfigSchema.safeParse(req.body);
      if (!parsed.success) {
        throw new BadRequestError("Invalid organization PKR payment configuration payload.", {
          code: "INVALID_PAYMENT_CONFIG",
          details: { issues: parsed.error.issues },
        });
      }
      const data = await PkrTournamentPaymentService.updateOrganizationPaymentConfig(
        orgId,
        req.user!.id,
        req.user!.role,
        parsed.data
      );
      res.json({ data });
    } catch (error) {
      next(error);
    }
  }

  static async getAthletePaymentOptions(req: Request, res: Response, next: NextFunction) {
    try {
      const eventId = uuidParamSchema.parse(req.params.id);
      const data = await PkrTournamentPaymentService.getAthletePaymentOptions(
        eventId,
        req.user!.id
      );
      res.json({ data });
    } catch (error) {
      next(error);
    }
  }

  static async submitManualPayment(req: Request, res: Response, next: NextFunction) {
    try {
      const eventId = uuidParamSchema.parse(req.params.id);
      const parsed = submitPaymentSchema.safeParse(req.body);
      if (!parsed.success) {
        throw new BadRequestError("Invalid manual PKR payment submission payload.", {
          code: "INVALID_PAYMENT_SUBMISSION",
          details: { issues: parsed.error.issues },
        });
      }
      const data = await PkrTournamentPaymentService.submitManualPayment({
        eventId,
        registrationId: parsed.data.registrationId,
        callerUserId: req.user!.id,
        paymentMethod: parsed.data.paymentMethod,
        amountPkr: parsed.data.amountPkr,
        reference: parsed.data.reference ?? parsed.data.transactionReference,
        receiptImageBase64: parsed.data.receiptImageBase64,
        receiptMimeType: parsed.data.receiptMimeType,
      });
      res.status(201).json({ data });
    } catch (error) {
      next(error);
    }
  }

  static async listEventPayments(req: Request, res: Response, next: NextFunction) {
    try {
      const eventId = uuidParamSchema.parse(req.params.id);
      const status = typeof req.query.status === "string" ? req.query.status : undefined;
      const data = await PkrTournamentPaymentService.listEventPayments(
        eventId,
        req.user!.id,
        status
      );
      res.json({ data });
    } catch (error) {
      next(error);
    }
  }

  static async getReceiptPreviewUrl(req: Request, res: Response, next: NextFunction) {
    try {
      const submissionId = uuidParamSchema.parse(req.params.submissionId);
      const data = await PkrTournamentPaymentService.getAuthorizedReceiptUrl(
        submissionId,
        req.user!.id
      );
      res.json({ data });
    } catch (error) {
      next(error);
    }
  }

  static async reviewPaymentSubmission(req: Request, res: Response, next: NextFunction) {
    try {
      const submissionId = uuidParamSchema.parse(req.params.submissionId);
      const parsed = reviewSubmissionSchema.safeParse(req.body);
      if (!parsed.success) {
        throw new BadRequestError("Invalid payment review payload.", {
          code: "INVALID_PAYMENT_REVIEW",
          details: { issues: parsed.error.issues },
        });
      }
      const data = await PkrTournamentPaymentService.reviewPaymentSubmission({
        submissionId,
        actorId: req.user!.id,
        decision: parsed.data.decision,
        rejectionReason: parsed.data.rejectionReason,
        expectedReviewVersion:
          parsed.data.expectedReviewVersion ?? parsed.data.expectedVersion,
      });
      res.json({ data });
    } catch (error) {
      next(error);
    }
  }

  static async confirmCashAtVenue(req: Request, res: Response, next: NextFunction) {
    try {
      const submissionId = uuidParamSchema.parse(req.params.submissionId);
      const data = await PkrTournamentPaymentService.confirmCashAtVenueCollection(
        submissionId,
        req.user!.id
      );
      res.json({ data });
    } catch (error) {
      next(error);
    }
  }
}

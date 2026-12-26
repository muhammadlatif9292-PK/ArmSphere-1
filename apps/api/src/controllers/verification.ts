import { Request, Response, NextFunction } from "express";
import { z } from "zod";
import { uuidString } from '../utils/validators.js';
import { BadRequestError } from "@armsphere/core";
import { IdentityReviewDecision, PhoneOtpPurpose } from "@armsphere/types";
import { IdentityVerificationService } from "../services/identityVerification.js";

const requestOtpSchema = z.object({
  phoneNumber: z.string().min(8).max(32),
  purpose: z.nativeEnum(PhoneOtpPurpose).optional(),
  installId: z.string().max(128).optional(),
  platform: z.string().max(32).optional(),
  attestationSignal: z.string().max(512).optional(),
});

const verifyOtpSchema = z.object({
  challengeId: uuidString(),
  phoneNumber: z.string().min(8).max(32),
  otpCode: z.string().regex(/^\d{6}$/, "Enter a 6-digit verification code."),
  installId: z.string().max(128).optional(),
  platform: z.string().max(32).optional(),
  attestationSignal: z.string().max(512).optional(),
});

const releasePhoneSchema = z.object({
  reason: z.string().max(240).optional(),
});

const submitIdentitySchema = z.object({
  cnicNumber: z.string().min(13).max(20),
  fullLegalName: z.string().min(2).max(150),
  dateOfBirth: z.string().min(8).max(40),
  cnicFrontImageBase64: z.string().min(32),
  cnicFrontMimeType: z.string().min(5).max(40),
  selfieImageBase64: z.string().min(32),
  selfieMimeType: z.string().min(5).max(40),
  privacyConsentAccepted: z.boolean(),
  ocrExtracted: z
    .object({
      cnicNumberDetected: z.boolean().optional(),
      fullNameDetected: z.string().max(150).nullable().optional(),
      dateOfBirthDetected: z.string().max(40).nullable().optional(),
      manualFallbackUsed: z.boolean().optional(),
    })
    .optional(),
});

const reviewSubmissionSchema = z.object({
  decision: z.nativeEnum(IdentityReviewDecision),
  reason: z.string().max(600).optional(),
  requestedFields: z
    .array(z.enum(["CNIC_FRONT", "LIVE_SELFIE", "FACE_VIDEO", "FULL_LEGAL_NAME", "CNIC_NUMBER", "DATE_OF_BIRTH"]))
    .optional(),
  expectedReviewVersion: z.number().int().min(0).optional(),
  overrideDecision: z.boolean().optional(),
});

const faceVideoUploadSlotSchema = z.object({
  mimeType: z.enum(["video/mp4", "video/quicktime"]),
  sizeBytes: z.number().int().min(1).max(25 * 1024 * 1024),
});

const submitFaceVideoSchema = z.object({
  documentId: uuidString(),
  fileKey: z.string().min(10).max(512),
  mimeType: z.enum(["video/mp4", "video/quicktime"]),
  sizeBytes: z.number().int().min(1).max(25 * 1024 * 1024),
  uploadToken: z.string().min(20).max(2048),
  sha256Hash: z.string().regex(/^[a-fA-F0-9]{64}$/).optional(),
  privacyConsentAccepted: z.boolean(),
});

const purgeBackedUpVideosSchema = z.object({
  documentIds: z.array(uuidString()).min(1).max(500),
  confirmDownloaded: z.boolean(),
});

export class VerificationController {
  static async getPrivacyPolicy(_req: Request, res: Response, next: NextFunction) {
    try {
      const disclosure = IdentityVerificationService.getPrivacyAndRetentionDisclosure();
      res.status(200).json({ data: disclosure });
    } catch (error) {
      next(error);
    }
  }

  static async getMyStatus(req: Request, res: Response, next: NextFunction) {
    try {
      const status = await IdentityVerificationService.getStatusForUser(req.user!.id);
      res.status(200).json({ data: status });
    } catch (error) {
      next(error);
    }
  }

  static async requestPhoneOtp(req: Request, res: Response, next: NextFunction) {
    try {
      const parsed = requestOtpSchema.safeParse(req.body);
      if (!parsed.success) {
        throw new BadRequestError("Invalid phone verification request payload.", {
          code: "INVALID_REQUEST_PAYLOAD",
          details: { issues: parsed.error.issues.map((i) => ({ path: i.path.join("."), message: i.message })) },
        });
      }

      const result = await IdentityVerificationService.requestPhoneOtp({
        userId: req.user!.id,
        phoneNumber: parsed.data.phoneNumber,
        purpose: parsed.data.purpose,
        installId: parsed.data.installId || (req.headers["x-app-install-id"] as string | undefined),
        platform: parsed.data.platform || (req.headers["x-client-platform"] as string | undefined),
        attestationSignal:
          parsed.data.attestationSignal || (req.headers["x-device-attestation"] as string | undefined),
        ipAddress: req.ip,
        userAgent: req.headers["user-agent"],
      });

      res.status(200).json({ data: result });
    } catch (error) {
      next(error);
    }
  }

  static async verifyPhoneOtp(req: Request, res: Response, next: NextFunction) {
    try {
      const parsed = verifyOtpSchema.safeParse(req.body);
      if (!parsed.success) {
        throw new BadRequestError("Enter a valid challenge ID, Pakistani mobile number, and 6-digit OTP.", {
          code: "INVALID_REQUEST_PAYLOAD",
        });
      }

      const result = await IdentityVerificationService.verifyPhoneOtp({
        userId: req.user!.id,
        challengeId: parsed.data.challengeId,
        phoneNumber: parsed.data.phoneNumber,
        otpCode: parsed.data.otpCode,
        installId: parsed.data.installId || (req.headers["x-app-install-id"] as string | undefined),
        platform: parsed.data.platform || (req.headers["x-client-platform"] as string | undefined),
        attestationSignal:
          parsed.data.attestationSignal || (req.headers["x-device-attestation"] as string | undefined),
        ipAddress: req.ip,
        userAgent: req.headers["user-agent"],
      });

      res.status(200).json({ data: result });
    } catch (error) {
      next(error);
    }
  }

  static async releaseMyPhone(req: Request, res: Response, next: NextFunction) {
    try {
      const parsed = releasePhoneSchema.safeParse(req.body ?? {});
      if (!parsed.success) {
        throw new BadRequestError("Invalid phone release payload.");
      }

      const result = await IdentityVerificationService.releaseVerifiedPhone({
        userId: req.user!.id,
        actorId: req.user!.id,
        reason: parsed.data.reason,
        ipAddress: req.ip,
        userAgent: req.headers["user-agent"],
      });

      res.status(200).json({ data: result });
    } catch (error) {
      next(error);
    }
  }

  static async submitIdentity(req: Request, res: Response, next: NextFunction) {
    try {
      const parsed = submitIdentitySchema.safeParse(req.body);
      if (!parsed.success) {
        throw new BadRequestError(
          "Please complete all required CNIC, personal detail, live selfie, and privacy consent fields.",
          {
            code: "INVALID_IDENTITY_SUBMISSION",
            details: { issues: parsed.error.issues.map((i) => ({ path: i.path.join("."), message: i.message })) },
          }
        );
      }

      const result = await IdentityVerificationService.submitIdentityVerification({
        userId: req.user!.id,
        ...parsed.data,
        ipAddress: req.ip,
        userAgent: req.headers["user-agent"],
      });

      res.status(201).json({ data: result });
    } catch (error) {
      next(error);
    }
  }

  static async listAdminQueue(req: Request, res: Response, next: NextFunction) {
    try {
      const status = typeof req.query.status === "string" ? req.query.status : undefined;
      const search = typeof req.query.search === "string" ? req.query.search : undefined;

      const items = await IdentityVerificationService.listAdminReviewQueue({
        actorUserId: req.user!.id,
        actorRole: req.user!.role,
        status,
        search,
      });

      res.status(200).json({ data: items });
    } catch (error) {
      next(error);
    }
  }

  static async getAdminSubmissionDetail(req: Request, res: Response, next: NextFunction) {
    try {
      const detail = await IdentityVerificationService.getSubmissionDetailForAdmin({
        submissionId: String(req.params.submissionId),
        actorUserId: req.user!.id,
        actorRole: req.user!.role,
        ipAddress: req.ip,
        userAgent: req.headers["user-agent"],
      });

      res.status(200).json({ data: detail });
    } catch (error) {
      next(error);
    }
  }

  static async getAdminSubmissionImageUrl(req: Request, res: Response, next: NextFunction) {
    try {
      const rawKind = String(req.params.kind || "").toUpperCase();
      if (rawKind !== "CNIC_FRONT" && rawKind !== "LIVE_SELFIE" && rawKind !== "FACE_VIDEO") {
        throw new BadRequestError("Document kind must be CNIC_FRONT, LIVE_SELFIE, or FACE_VIDEO.");
      }

      const access = await IdentityVerificationService.getPrivateDocumentSignedUrl({
        submissionId: String(req.params.submissionId),
        kind: rawKind,
        actorUserId: req.user!.id,
        actorRole: req.user!.role,
        ipAddress: req.ip,
        userAgent: req.headers["user-agent"],
      });

      res.status(200).json({ data: access });
    } catch (error) {
      next(error);
    }
  }

  static async requestFaceVideoUploadSlot(req: Request, res: Response, next: NextFunction) {
    try {
      const parsed = faceVideoUploadSlotSchema.safeParse(req.body);
      if (!parsed.success) {
        throw new BadRequestError("Invalid face video upload request.", {
          code: "INVALID_FACE_VIDEO_REQUEST",
          details: { issues: parsed.error.issues.map((i) => ({ path: i.path.join("."), message: i.message })) },
        });
      }
      const slot = await IdentityVerificationService.requestFaceVideoUploadSlot({
        userId: req.user!.id,
        ...parsed.data,
      });
      res.status(200).json({ data: slot });
    } catch (error) {
      next(error);
    }
  }

  static async submitFaceVideo(req: Request, res: Response, next: NextFunction) {
    try {
      const parsed = submitFaceVideoSchema.safeParse(req.body);
      if (!parsed.success) {
        throw new BadRequestError("Invalid face video submission payload.", {
          code: "INVALID_FACE_VIDEO_SUBMISSION",
          details: { issues: parsed.error.issues.map((i) => ({ path: i.path.join("."), message: i.message })) },
        });
      }
      const result = await IdentityVerificationService.submitFaceVideoVerification({
        userId: req.user!.id,
        ...parsed.data,
        ipAddress: req.ip,
        userAgent: req.headers["user-agent"],
      });
      res.status(201).json({ data: result });
    } catch (error) {
      next(error);
    }
  }

  static async exportApprovedFaceVideosManifest(req: Request, res: Response, next: NextFunction) {
    try {
      const manifest = await IdentityVerificationService.listApprovedFaceVideosForBackup({
        actorUserId: req.user!.id,
        actorRole: req.user!.role,
      });
      res.status(200).json({ data: manifest });
    } catch (error) {
      next(error);
    }
  }

  static async purgeBackedUpFaceVideos(req: Request, res: Response, next: NextFunction) {
    try {
      const parsed = purgeBackedUpVideosSchema.safeParse(req.body);
      if (!parsed.success) {
        throw new BadRequestError("Invalid purge request payload.", {
          code: "INVALID_PURGE_PAYLOAD",
          details: { issues: parsed.error.issues.map((i) => ({ path: i.path.join("."), message: i.message })) },
        });
      }
      const result = await IdentityVerificationService.purgeBackedUpFaceVideos({
        actorUserId: req.user!.id,
        actorRole: req.user!.role,
        documentIds: parsed.data.documentIds,
        confirmDownloaded: parsed.data.confirmDownloaded,
        ipAddress: req.ip,
        userAgent: req.headers["user-agent"],
      });
      res.status(200).json({ data: result });
    } catch (error) {
      next(error);
    }
  }

  static async reviewAdminSubmission(req: Request, res: Response, next: NextFunction) {
    try {
      const parsed = reviewSubmissionSchema.safeParse(req.body);
      if (!parsed.success) {
        throw new BadRequestError("Invalid identity review decision payload.", {
          code: "INVALID_REVIEW_PAYLOAD",
          details: { issues: parsed.error.issues.map((i) => ({ path: i.path.join("."), message: i.message })) },
        });
      }

      const result = await IdentityVerificationService.reviewSubmission({
        submissionId: String(req.params.submissionId),
        actorUserId: req.user!.id,
        actorRole: req.user!.role,
        decision: parsed.data.decision,
        reason: parsed.data.reason,
        requestedFields: parsed.data.requestedFields,
        expectedReviewVersion: parsed.data.expectedReviewVersion,
        overrideDecision: parsed.data.overrideDecision,
        ipAddress: req.ip,
        userAgent: req.headers["user-agent"],
      });

      res.status(200).json({ data: result });
    } catch (error) {
      next(error);
    }
  }
}

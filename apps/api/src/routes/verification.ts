import { Router } from "express";
import { UserRole } from "@armsphere/types";
import { authenticate, requireRole } from "../middlewares/auth.js";
import { rateLimiter } from "../middlewares/security.js";
import { VerificationController } from "../controllers/verification.js";

export const verificationRouter = Router();

// Publicly readable privacy, consent, retention, and recovery disclosure
verificationRouter.get("/privacy-policy", VerificationController.getPrivacyPolicy);

// Authenticated athlete verification endpoints
verificationRouter.get("/status", authenticate, VerificationController.getMyStatus);
verificationRouter.post(
  "/face-video/upload-slot",
  rateLimiter(60 * 1000, 10, "verification:face-video-slot"),
  authenticate,
  VerificationController.requestFaceVideoUploadSlot
);
verificationRouter.post(
  "/face-video/submit",
  rateLimiter(60 * 1000, 10, "verification:face-video-submit"),
  authenticate,
  VerificationController.submitFaceVideo
);
verificationRouter.post("/phone/request-otp", authenticate, VerificationController.requestPhoneOtp);
verificationRouter.post("/phone/verify-otp", authenticate, VerificationController.verifyPhoneOtp);
verificationRouter.post("/phone/release", authenticate, VerificationController.releaseMyPhone);
verificationRouter.post("/identity/submit", authenticate, VerificationController.submitIdentity);

// Authorized Admin identity review queue & private short-lived document access
const adminReviewGuard = [
  authenticate,
  requireRole(
    UserRole.SYSTEM_ADMIN,
    UserRole.NATIONAL_DIRECTOR,
    UserRole.PROVINCIAL_DIRECTOR,
    UserRole.COMPLIANCE_OFFICER
  ),
];

verificationRouter.get("/admin/queue", ...adminReviewGuard, VerificationController.listAdminQueue);
verificationRouter.get(
  "/admin/approved-videos/export-manifest",
  rateLimiter(60 * 1000, 15, "verification:admin-video-export"),
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN),
  VerificationController.exportApprovedFaceVideosManifest
);
verificationRouter.post(
  "/admin/approved-videos/purge",
  rateLimiter(60 * 1000, 10, "verification:admin-video-purge"),
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN),
  VerificationController.purgeBackedUpFaceVideos
);
verificationRouter.get(
  "/admin/submissions/:submissionId",
  ...adminReviewGuard,
  VerificationController.getAdminSubmissionDetail
);
verificationRouter.get(
  "/admin/submissions/:submissionId/images/:kind",
  ...adminReviewGuard,
  VerificationController.getAdminSubmissionImageUrl
);
verificationRouter.post(
  "/admin/submissions/:submissionId/review",
  ...adminReviewGuard,
  VerificationController.reviewAdminSubmission
);

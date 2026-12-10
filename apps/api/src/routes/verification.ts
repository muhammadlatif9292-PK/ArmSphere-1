import { Router } from "express";
import { UserRole } from "@armsphere/types";
import { authenticate, requireRole } from "../middlewares/auth.js";
import { VerificationController } from "../controllers/verification.js";

export const verificationRouter = Router();

// Publicly readable privacy, consent, retention, and recovery disclosure
verificationRouter.get("/privacy-policy", VerificationController.getPrivacyPolicy);

// Authenticated athlete verification endpoints
verificationRouter.get("/status", authenticate, VerificationController.getMyStatus);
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

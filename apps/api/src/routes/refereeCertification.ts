import { Router } from "express";
import { RefereeCertificationController } from "../controllers/refereeCertification.js";
import { TeamChallengeController } from "../controllers/teamChallenge.js";
import { authenticate, requireRole } from "../middlewares/auth.js";
import { UserRole } from "@armsphere/types";

export const refereeCertificationRouter = Router();

// List certified referees eligible for Official Rated Club Wars (excludes competing team members)
refereeCertificationRouter.get(
  "/certified",
  authenticate,
  TeamChallengeController.listCertifiedReferees
);

// List referee's Official Rated Club War assignments (INVITED and ACCEPTED)
refereeCertificationRouter.get(
  "/assignments",
  authenticate,
  TeamChallengeController.listRefereeAssignments
);

// Issue a certification (Admin only)
refereeCertificationRouter.post(
  "/:userId/certifications",
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN, UserRole.NATIONAL_DIRECTOR, UserRole.PROVINCIAL_DIRECTOR),
  RefereeCertificationController.issueCertification
);

// List referee certifications (own user or admin can view)
refereeCertificationRouter.get(
  "/:userId/certifications",
  authenticate,
  RefereeCertificationController.listCertifications
);

// Revoke a certification (Admin only)
refereeCertificationRouter.patch(
  "/certifications/:id/revoke",
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN, UserRole.NATIONAL_DIRECTOR, UserRole.PROVINCIAL_DIRECTOR),
  RefereeCertificationController.revokeCertification
);

// List referee certifications by province (Directors / Admin)
refereeCertificationRouter.get(
  "/by-province/:province",
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN, UserRole.NATIONAL_DIRECTOR, UserRole.PROVINCIAL_DIRECTOR),
  RefereeCertificationController.listCertificationsByProvince
);

export default refereeCertificationRouter;

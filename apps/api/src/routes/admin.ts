import { Router } from "express";
import { AdministrationController } from "../controllers/administration.js";
import { OrganizationController } from "../controllers/organization.js";
import { WaitlistController } from "../controllers/waitlist.js";
import { authenticate, requireRole } from "../middlewares/auth.js";
import { rateLimiter } from "../middlewares/security.js";
import { UserRole } from "@armsphere/types";

export const adminRouter = Router();

// 1. Executive Dashboard (Accessible to all authorized roles)
adminRouter.get(
  "/dashboard/stats",
  authenticate,
  requireRole(
    UserRole.SYSTEM_ADMIN,
    UserRole.NATIONAL_DIRECTOR,
    UserRole.PROVINCIAL_DIRECTOR,
    UserRole.TOURNAMENT_OPERATOR,
    UserRole.COMPLIANCE_OFFICER,
    UserRole.SUPPORT_AGENT
  ),
  AdministrationController.getDashboardStats
);

// 2. Athlete Administration
adminRouter.get(
  "/athletes",
  authenticate,
  requireRole(
    UserRole.SYSTEM_ADMIN,
    UserRole.NATIONAL_DIRECTOR,
    UserRole.PROVINCIAL_DIRECTOR,
    UserRole.TOURNAMENT_OPERATOR,
    UserRole.COMPLIANCE_OFFICER,
    UserRole.SUPPORT_AGENT
  ),
  AdministrationController.getAthletes
);

adminRouter.post(
  "/athletes/:id/review",
  authenticate,
  requireRole(
    UserRole.SYSTEM_ADMIN,
    UserRole.NATIONAL_DIRECTOR,
    UserRole.PROVINCIAL_DIRECTOR,
    UserRole.COMPLIANCE_OFFICER
  ),
  AdministrationController.reviewProfile
);

adminRouter.post(
  "/athletes/:id/suspend",
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN, UserRole.NATIONAL_DIRECTOR, UserRole.PROVINCIAL_DIRECTOR),
  AdministrationController.suspendAthlete
);

adminRouter.post(
  "/athletes/:id/blacklist",
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN, UserRole.NATIONAL_DIRECTOR),
  AdministrationController.blacklistAthlete
);

adminRouter.post(
  "/athletes/:id/recover",
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN, UserRole.NATIONAL_DIRECTOR),
  AdministrationController.recoverAthlete
);

adminRouter.patch(
  "/athletes/:id/correct",
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN, UserRole.NATIONAL_DIRECTOR),
  AdministrationController.manualCorrection
);

// 3. Referee Administration
adminRouter.get(
  "/referees",
  authenticate,
  requireRole(
    UserRole.SYSTEM_ADMIN,
    UserRole.NATIONAL_DIRECTOR,
    UserRole.PROVINCIAL_DIRECTOR,
    UserRole.COMPLIANCE_OFFICER
  ),
  AdministrationController.getReferees
);

adminRouter.post(
  "/referees/:id/license",
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN, UserRole.NATIONAL_DIRECTOR),
  AdministrationController.updateRefereeLicense
);

adminRouter.post(
  "/referees/:id/suspend",
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN, UserRole.NATIONAL_DIRECTOR),
  AdministrationController.handleRefereeSuspension
);

adminRouter.post(
  "/referees/:id/region",
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN, UserRole.NATIONAL_DIRECTOR, UserRole.PROVINCIAL_DIRECTOR),
  AdministrationController.assignRefereeRegion
);

// 4. Match Administration
adminRouter.get(
  "/matches",
  authenticate,
  requireRole(
    UserRole.SYSTEM_ADMIN,
    UserRole.NATIONAL_DIRECTOR,
    UserRole.PROVINCIAL_DIRECTOR,
    UserRole.TOURNAMENT_OPERATOR,
    UserRole.COMPLIANCE_OFFICER
  ),
  AdministrationController.getMatches
);

adminRouter.get(
  "/matches/:id",
  authenticate,
  requireRole(
    UserRole.SYSTEM_ADMIN,
    UserRole.NATIONAL_DIRECTOR,
    UserRole.PROVINCIAL_DIRECTOR,
    UserRole.COMPLIANCE_OFFICER
  ),
  AdministrationController.inspectMatch
);

adminRouter.post(
  "/matches/:id/correct",
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN, UserRole.NATIONAL_DIRECTOR),
  AdministrationController.scoreCorrection
);

adminRouter.post(
  "/matches/:id/void",
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN, UserRole.NATIONAL_DIRECTOR),
  AdministrationController.voidMatch
);

// 5. Tournament Administration
adminRouter.get(
  "/events",
  authenticate,
  requireRole(
    UserRole.SYSTEM_ADMIN,
    UserRole.NATIONAL_DIRECTOR,
    UserRole.PROVINCIAL_DIRECTOR,
    UserRole.TOURNAMENT_OPERATOR
  ),
  AdministrationController.getEvents
);

adminRouter.post(
  "/events/weighin",
  authenticate,
  requireRole(
    UserRole.SYSTEM_ADMIN,
    UserRole.NATIONAL_DIRECTOR,
    UserRole.PROVINCIAL_DIRECTOR,
    UserRole.TOURNAMENT_OPERATOR
  ),
  AdministrationController.manageWeighIn
);

// 6. Championship Administration
adminRouter.post(
  "/championships/titles/:id",
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN, UserRole.NATIONAL_DIRECTOR),
  AdministrationController.manageChampionshipTitle
);

// 7. Disputes & Sanctions Center
adminRouter.get(
  "/disputes",
  authenticate,
  requireRole(
    UserRole.SYSTEM_ADMIN,
    UserRole.NATIONAL_DIRECTOR,
    UserRole.PROVINCIAL_DIRECTOR,
    UserRole.COMPLIANCE_OFFICER,
    UserRole.SUPPORT_AGENT
  ),
  AdministrationController.getDisputesTimeline
);

adminRouter.post(
  "/disputes/:id/resolve",
  authenticate,
  requireRole(
    UserRole.SYSTEM_ADMIN,
    UserRole.NATIONAL_DIRECTOR,
    UserRole.PROVINCIAL_DIRECTOR,
    UserRole.COMPLIANCE_OFFICER
  ),
  AdministrationController.resolveDisputeCase
);

// 8. Immutable Audit Explorer
adminRouter.get(
  "/audit/events",
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN, UserRole.COMPLIANCE_OFFICER),
  AdministrationController.getAuditEvents
);

adminRouter.get(
  "/audit/verify",
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN, UserRole.COMPLIANCE_OFFICER),
  AdministrationController.verifyImmutableAuditLedger
);

// 11. Background Workers
adminRouter.post(
  "/workers/trigger",
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN),
  AdministrationController.triggerWorkerJob
);

adminRouter.post(
  "/scheduled-jobs/run",
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN),
  AdministrationController.runScheduledJobs
);

// 12. Reporting / Exports
adminRouter.post(
  "/reports/export",
  authenticate,
  requireRole(
    UserRole.SYSTEM_ADMIN,
    UserRole.NATIONAL_DIRECTOR,
    UserRole.PROVINCIAL_DIRECTOR,
    UserRole.COMPLIANCE_OFFICER
  ),
  AdministrationController.exportReport
);

// 13. Role Applications Management
adminRouter.get(
  "/roles/applications",
  authenticate,
  requireRole(
    UserRole.SYSTEM_ADMIN,
    UserRole.NATIONAL_DIRECTOR,
    UserRole.PROVINCIAL_DIRECTOR
  ),
  AdministrationController.getRoleApplications
);

adminRouter.post(
  "/roles/applications/:id/review",
  authenticate,
  requireRole(
    UserRole.SYSTEM_ADMIN,
    UserRole.NATIONAL_DIRECTOR,
    UserRole.PROVINCIAL_DIRECTOR
  ),
  AdministrationController.reviewRoleApplication
);

adminRouter.post(
  "/roles/applications/:id/override",
  authenticate,
  requireRole(
    UserRole.SYSTEM_ADMIN,
    UserRole.NATIONAL_DIRECTOR
  ),
  AdministrationController.overrideRoleApplication
);

adminRouter.post(
  "/certifications/grant",
  authenticate,
  requireRole(
    UserRole.SYSTEM_ADMIN,
    UserRole.NATIONAL_DIRECTOR
  ),
  AdministrationController.adminGrantCertification
);

adminRouter.post(
  "/certifications/:id/override",
  authenticate,
  requireRole(
    UserRole.SYSTEM_ADMIN,
    UserRole.NATIONAL_DIRECTOR
  ),
  AdministrationController.adminOverrideCertification
);

adminRouter.post(
  "/roles/grant",
  authenticate,
  requireRole(
    UserRole.SYSTEM_ADMIN,
    UserRole.NATIONAL_DIRECTOR
  ),
  AdministrationController.grantUserRole
);

// Admin Organization Provisioning & Code Management
adminRouter.post(
  "/organizations",
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN, UserRole.NATIONAL_DIRECTOR),
  OrganizationController.adminCreate
);

adminRouter.post(
  "/organizations/:id/rotate-code",
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN, UserRole.NATIONAL_DIRECTOR),
  OrganizationController.adminRotateCode
);

// 14. Launch Hub Interest List, Campaign Config & Theme Entitlement Administration
adminRouter.get(
  "/launch-interest",
  rateLimiter(60 * 1000, 60, "admin:launch-interest-list"),
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN, UserRole.NATIONAL_DIRECTOR),
  WaitlistController.adminListLaunchInterest
);

adminRouter.get(
  "/launch-interest/export",
  rateLimiter(60 * 1000, 20, "admin:launch-interest-export"),
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN),
  WaitlistController.adminExportLaunchInterestCsv
);

adminRouter.get(
  "/waitlist/summary",
  rateLimiter(60 * 1000, 60, "admin:waitlist-summary"),
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN, UserRole.NATIONAL_DIRECTOR),
  WaitlistController.adminGetSummary
);

adminRouter.get(
  "/waitlist/entries",
  rateLimiter(60 * 1000, 60, "admin:waitlist-entries"),
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN, UserRole.NATIONAL_DIRECTOR),
  WaitlistController.adminListEntries
);

adminRouter.patch(
  "/waitlist/campaign",
  rateLimiter(60 * 1000, 20, "admin:waitlist-campaign"),
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN),
  WaitlistController.adminUpdateCampaign
);

adminRouter.post(
  "/waitlist/entries/:id/resend",
  rateLimiter(60 * 1000, 20, "admin:waitlist-resend"),
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN),
  WaitlistController.adminResendVerification
);

adminRouter.patch(
  "/waitlist/entries/:id",
  rateLimiter(60 * 1000, 30, "admin:waitlist-correct"),
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN),
  WaitlistController.adminCorrectEntry
);

adminRouter.post(
  "/waitlist/entitlements/grant",
  rateLimiter(60 * 1000, 20, "admin:waitlist-grant"),
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN),
  WaitlistController.adminGrantThemeEntitlement
);

adminRouter.post(
  "/waitlist/entitlements/revoke",
  rateLimiter(60 * 1000, 20, "admin:waitlist-revoke"),
  authenticate,
  requireRole(UserRole.SYSTEM_ADMIN),
  WaitlistController.adminRevokeThemeEntitlement
);

export default adminRouter;

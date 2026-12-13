import { Router } from "express";
import { TournamentController } from "../controllers/tournament.js";
import { PkrTournamentPaymentController } from "../controllers/pkrTournamentPayment.js";
import { authenticate, optionalAuthenticate, requireRole } from "../middlewares/auth.js";
import { UserRole } from "@armsphere/types";
import { rateLimiter } from "../middlewares/security.js";

export const tournamentRouter = Router();

// --- Event Management ---
tournamentRouter.get(
  "/events",
  optionalAuthenticate,
  TournamentController.listEvents
);

tournamentRouter.get(
  "/events/:id",
  optionalAuthenticate,
  TournamentController.getEvent
);

tournamentRouter.post(
  "/events",
  authenticate,
  requireRole(UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.createEvent
);

tournamentRouter.put(
  "/events/:id",
  authenticate,
  requireRole(UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.editEvent
);

tournamentRouter.patch(
  "/events/:id",
  authenticate,
  TournamentController.patchEvent
);

tournamentRouter.get(
  "/events/:id/registrations",
  authenticate,
  TournamentController.getEventRegistrations
);

tournamentRouter.get(
  "/events/:id/my-registration",
  authenticate,
  TournamentController.getMyEventRegistration
);

tournamentRouter.patch(
  "/events/:id/registrations/me",
  authenticate,
  TournamentController.updateMyEventRegistration
);

tournamentRouter.post(
  "/events/:id/cancel",
  authenticate,
  requireRole(UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.cancelEvent
);

tournamentRouter.delete(
  "/events/:id",
  authenticate,
  requireRole(UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.deleteEvent
);

tournamentRouter.delete(
  "/:id",
  authenticate,
  requireRole(UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.deleteEvent
);

tournamentRouter.post(
  "/events/:id/publish",
  authenticate,
  requireRole(UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.publishEvent
);

tournamentRouter.post(
  "/events/:id/complete",
  authenticate,
  requireRole(UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.completeEvent
);

// --- Athlete Registration ---
tournamentRouter.post(
  "/registrations",
  authenticate,
  rateLimiter(60 * 1000, 5),
  TournamentController.registerAthlete
);

tournamentRouter.post(
  "/registrations/:id/approve",
  authenticate,
  requireRole(UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.approveRegistration
);

tournamentRouter.post(
  "/registrations/:id/confirm-manual-payment",
  authenticate,
  TournamentController.confirmManualPayment
);

// --- Manual PKR Tournament Payments (v1: Raast, Easypaisa, JazzCash, Bank IBFT, Cash at Venue) ---
tournamentRouter.get(
  "/events/:id/payment-config",
  authenticate,
  PkrTournamentPaymentController.getOrganizerPaymentConfig
);

tournamentRouter.put(
  "/events/:id/payment-config",
  authenticate,
  PkrTournamentPaymentController.updateOrganizerPaymentConfig
);

tournamentRouter.put(
  "/organizations/:orgId/payment-config",
  authenticate,
  PkrTournamentPaymentController.updateOrganizationPaymentConfig
);

tournamentRouter.get(
  "/events/:id/payment-options",
  authenticate,
  PkrTournamentPaymentController.getAthletePaymentOptions
);

tournamentRouter.post(
  "/events/:id/payments/submit",
  authenticate,
  rateLimiter(60 * 1000, 15),
  PkrTournamentPaymentController.submitManualPayment
);

tournamentRouter.get(
  "/events/:id/payments",
  authenticate,
  PkrTournamentPaymentController.listEventPayments
);

tournamentRouter.get(
  "/payments/:submissionId/receipt-url",
  authenticate,
  PkrTournamentPaymentController.getReceiptPreviewUrl
);

tournamentRouter.post(
  "/payments/:submissionId/review",
  authenticate,
  PkrTournamentPaymentController.reviewPaymentSubmission
);

tournamentRouter.post(
  "/payments/:submissionId/confirm-cash",
  authenticate,
  PkrTournamentPaymentController.confirmCashAtVenue
);

// --- Weigh-In System ---
tournamentRouter.post(
  "/weighins",
  authenticate,
  requireRole(UserRole.REFEREE, UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.recordWeighIn
);

tournamentRouter.post(
  "/registrations/reassign",
  authenticate,
  requireRole(UserRole.REFEREE, UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.reassignRegistration
);

tournamentRouter.post(
  "/registrations/:id/certify",
  authenticate,
  requireRole(UserRole.REFEREE, UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.certifyWeighIn
);

// --- Unified Permanent Profile QR Verification Chain ---
tournamentRouter.post(
  "/events/:id/gate/verify-qr",
  authenticate,
  requireRole(UserRole.REFEREE, UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.verifyEntranceQr
);

tournamentRouter.post(
  "/events/:id/weigh-in/scan-qr",
  authenticate,
  requireRole(UserRole.REFEREE, UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.scanWeighInQr
);

tournamentRouter.post(
  "/events/:id/tables/:tableId/verify-athlete-qr",
  authenticate,
  requireRole(UserRole.REFEREE, UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.verifyTableAthleteQr
);

// --- Seeding & Brackets ---
tournamentRouter.post(
  "/brackets",
  authenticate,
  requireRole(UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.createBracket
);

tournamentRouter.get(
  "/brackets",
  authenticate,
  TournamentController.listBrackets
);

tournamentRouter.get(
  "/brackets/:id",
  authenticate,
  TournamentController.getBracket
);

tournamentRouter.post(
  "/brackets/:id/seeds",
  authenticate,
  requireRole(UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.generateSeeds
);

tournamentRouter.post(
  "/brackets/seeds/override",
  authenticate,
  requireRole(UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.overrideSeed
);

tournamentRouter.post(
  "/brackets/:id/seeds/lock",
  authenticate,
  requireRole(UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.lockSeeds
);

tournamentRouter.post(
  "/brackets/:id/generate",
  authenticate,
  requireRole(UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.generateBracketMatches
);

// --- Table & Referee Match Management ---
tournamentRouter.get(
  "/events/:id/tables",
  authenticate,
  requireRole(UserRole.REFEREE, UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.getEventTables
);

tournamentRouter.post(
  "/events/:id/tables",
  authenticate,
  requireRole(UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.createTable
);

tournamentRouter.get(
  "/tables",
  authenticate,
  requireRole(UserRole.REFEREE, UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.listTables
);

tournamentRouter.post(
  "/tables",
  authenticate,
  requireRole(UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.createTable
);

tournamentRouter.get(
  "/events/:id/matches",
  authenticate,
  requireRole(UserRole.REFEREE, UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.getEventMatches
);

tournamentRouter.post(
  "/matches/referee",
  authenticate,
  requireRole(UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.assignReferee
);

tournamentRouter.post(
  "/matches/call",
  authenticate,
  requireRole(UserRole.REFEREE, UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.callMatchToTable
);

tournamentRouter.post(
  "/matches/unassign",
  authenticate,
  requireRole(UserRole.REFEREE, UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.unassignMatch
);

tournamentRouter.post(
  "/tables/queue",
  authenticate,
  requireRole(UserRole.REFEREE, UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.queueMatch
);

tournamentRouter.post(
  "/tables/queue/rebalance",
  authenticate,
  requireRole(UserRole.REFEREE, UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.rebalanceQueue
);

tournamentRouter.post(
  "/matches/result",
  authenticate,
  requireRole(UserRole.REFEREE, UserRole.TOURNAMENT_OPERATOR, UserRole.PROVINCIAL_DIRECTOR, UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.submitMatchResult
);

// --- Metrics & Reports ---
tournamentRouter.get(
  "/events/:id/stats",
  authenticate,
  TournamentController.getEventStats
);

tournamentRouter.get(
  "/metrics/participation",
  authenticate,
  TournamentController.getParticipationMetrics
);

tournamentRouter.get(
  "/events/:id/medals",
  authenticate,
  TournamentController.getMedalTable
);

tournamentRouter.get(
  "/events/:id/awards",
  authenticate,
  TournamentController.getAwards
);

tournamentRouter.get(
  "/:id/awards",
  authenticate,
  TournamentController.getAwards
);

tournamentRouter.get(
  "/events/:id/club-standings",
  authenticate,
  TournamentController.getClubStandings
);

// --- Official Documents & Sanction Certificate Management ---
tournamentRouter.get(
  "/events/:id/documents",
  authenticate,
  TournamentController.listEventDocuments
);

tournamentRouter.get(
  "/events/:id/documents/:documentId",
  authenticate,
  TournamentController.getEventDocument
);

tournamentRouter.post(
  "/events/:id/sanction-certificate",
  authenticate,
  requireRole(UserRole.NATIONAL_DIRECTOR, UserRole.SYSTEM_ADMIN),
  TournamentController.issueSanctionCertificate
);

tournamentRouter.get(
  "/events/:id/sanction-certificate",
  authenticate,
  TournamentController.getSanctionCertificateStatus
);

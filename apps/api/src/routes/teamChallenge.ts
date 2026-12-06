import { Router } from "express";
import { TeamChallengeController } from "../controllers/teamChallenge.js";
import { authenticate } from "../middlewares/auth.js";

export const teamChallengeRouter = Router();

// Certified Referee Discovery & Referee Club War Assignments (placed before /:id param routes)
teamChallengeRouter.get(
  "/referees/certified",
  authenticate,
  TeamChallengeController.listCertifiedReferees
);
teamChallengeRouter.get(
  "/referee/assignments",
  authenticate,
  TeamChallengeController.listRefereeAssignments
);

// Team-scoped Challenge Directory
teamChallengeRouter.get(
  "/team/:teamId",
  authenticate,
  TeamChallengeController.listTeamChallenges
);

// Root Challenge CRUD
teamChallengeRouter.post(
  "/",
  authenticate,
  TeamChallengeController.createChallenge
);
teamChallengeRouter.get(
  "/",
  authenticate,
  TeamChallengeController.listChallenges
);
teamChallengeRouter.get(
  "/:id",
  authenticate,
  TeamChallengeController.getChallenge
);

// Lineup Mirror-Matching, Counter-Edit & Approval
teamChallengeRouter.post(
  "/:id/mirror-match",
  authenticate,
  TeamChallengeController.mirrorMatch
);
teamChallengeRouter.post(
  "/:id/counter-edit",
  authenticate,
  TeamChallengeController.counterEdit
);
teamChallengeRouter.post(
  "/:id/approve-counter",
  authenticate,
  TeamChallengeController.approveCounter
);

// Athlete Per-Bout Readiness Toggle
teamChallengeRouter.patch(
  "/:id/bouts/:boutId/readiness",
  authenticate,
  TeamChallengeController.updateBoutReadiness
);

// Permanent Profile QR Pre-Bout Verification & Official Referee Scorepad Result Bridge
teamChallengeRouter.post(
  "/:id/bouts/:boutId/verify-qr",
  authenticate,
  TeamChallengeController.verifyBoutParticipantQr
);
teamChallengeRouter.post(
  "/:id/verify-qr",
  authenticate,
  TeamChallengeController.verifyBoutParticipantQr
);
teamChallengeRouter.post(
  "/:id/bouts/:boutId/result",
  authenticate,
  TeamChallengeController.submitOfficialBoutResult
);

// Certified Referee Invitation & Response
teamChallengeRouter.post(
  "/:id/referee/invite",
  authenticate,
  TeamChallengeController.inviteReferee
);
teamChallengeRouter.post(
  "/:id/referee/respond",
  authenticate,
  TeamChallengeController.respondReferee
);

// 2-Captain Schedule Propose & Confirm
teamChallengeRouter.post(
  "/:id/schedule/propose",
  authenticate,
  TeamChallengeController.proposeSchedule
);
teamChallengeRouter.post(
  "/:id/schedule/confirm",
  authenticate,
  TeamChallengeController.confirmSchedule
);

// Canonical Captain-to-Captain Direct Message Thread
teamChallengeRouter.post(
  "/:id/captain-chat",
  authenticate,
  TeamChallengeController.openCaptainChat
);

// Friendly Mode 2-Captain Scorecard Submission & Confirmation
teamChallengeRouter.post(
  "/:id/friendly-scorecard",
  authenticate,
  TeamChallengeController.submitFriendlyScorecard
);
teamChallengeRouter.post(
  "/:id/friendly-scorecard/confirm",
  authenticate,
  TeamChallengeController.confirmFriendlyScorecard
);

// Decline / Cancel Challenge
teamChallengeRouter.post(
  "/:id/decline",
  authenticate,
  TeamChallengeController.declineChallenge
);
teamChallengeRouter.post(
  "/:id/cancel",
  authenticate,
  TeamChallengeController.cancelChallenge
);

export default teamChallengeRouter;

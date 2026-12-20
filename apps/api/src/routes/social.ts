import { Router } from "express";
import { SocialController } from "../controllers/social.js";
import { TeamChallengeController } from "../controllers/teamChallenge.js";
import { TeamCertificationController } from "../controllers/teamCertification.js";
import { authenticate } from "../middlewares/auth.js";

export const socialRouter = Router();

// Follow actions (requires authentication)
socialRouter.post("/follow", authenticate, SocialController.follow);
socialRouter.delete("/follow/:followingId", authenticate, SocialController.unfollow);
socialRouter.get("/follow-status/:followingId", authenticate, SocialController.getFollowStatus);

// Follow lists (requires authentication)
socialRouter.get("/followers/:athleteId", authenticate, SocialController.getFollowers);
socialRouter.get("/following/:athleteId", authenticate, SocialController.getFollowing);

// Blocking actions (requires authentication)
socialRouter.post("/block/:athleteId", authenticate, SocialController.block);
socialRouter.delete("/block/:athleteId", authenticate, SocialController.unblock);
socialRouter.get("/blocked", authenticate, SocialController.getBlocked);

// Team actions (requires authentication)
socialRouter.get("/teams", authenticate, SocialController.listTeams);
socialRouter.get("/teams/explore", authenticate, SocialController.exploreTeams);
socialRouter.get("/teams/eligible-issuers", authenticate, TeamCertificationController.listEligibleTeams);
socialRouter.post("/teams", authenticate, SocialController.createTeam);
socialRouter.get("/teams/:teamId/challenges", authenticate, TeamChallengeController.listTeamChallenges);
socialRouter.get("/teams/:teamId/certification-eligibility", authenticate, TeamCertificationController.getEligibility);
socialRouter.get("/teams/:teamId/certifications/requests", authenticate, TeamCertificationController.listRequests);
socialRouter.post("/teams/:teamId/certifications/requests/:requestId/review", authenticate, TeamCertificationController.reviewRequest);
socialRouter.get("/teams/:teamId/certifications", authenticate, TeamCertificationController.listCertifications);
socialRouter.post("/teams/:teamId/certifications/grant", authenticate, TeamCertificationController.grantCertification);
socialRouter.patch("/teams/:teamId/certifications/:certId/revoke", authenticate, TeamCertificationController.revokeCertification);
socialRouter.get("/teams/:teamId", authenticate, SocialController.getTeam);
socialRouter.patch("/teams/:teamId", authenticate, SocialController.updateTeam);
socialRouter.delete("/teams/:teamId", authenticate, SocialController.deleteTeam);
socialRouter.post("/teams/:teamId/members", authenticate, SocialController.addTeamMember);
socialRouter.patch("/teams/:teamId/members/:athleteId/role", authenticate, SocialController.updateTeamMemberRole);
socialRouter.delete("/teams/:teamId/members/:athleteId", authenticate, SocialController.removeTeamMember);
socialRouter.post("/teams/:teamId/leave", authenticate, SocialController.leaveTeam);
socialRouter.get("/my-teams", authenticate, SocialController.getMyTeams);

export default socialRouter;

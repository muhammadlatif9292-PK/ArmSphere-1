import express, { Router } from "express";
import { WaitlistController } from "../controllers/waitlist.js";
import { authenticate } from "../middlewares/auth.js";
import { rateLimiter } from "../middlewares/security.js";

/**
 * Simplified pre-launch interest endpoints (no email verification, no account creation).
 */
export const launchInterestRouter = Router();

launchInterestRouter.post(
  "/",
  rateLimiter(60 * 1000, 10, "launch-interest:submit"),
  WaitlistController.submitLaunchInterest
);

launchInterestRouter.get(
  "/count",
  rateLimiter(60 * 1000, 60, "launch-interest:count"),
  WaitlistController.getLaunchInterestCount
);

/**
 * Legacy public waitlist verification/claim endpoints — safely deactivated (410 Gone)
 * following the owner-approved Launch Strategy Simplification.
 */
export const waitlistRouter = Router();

waitlistRouter.post("/", rateLimiter(60 * 1000, 20, "waitlist:deprecated-join"), WaitlistController.deprecatedWaitlistFlow);
waitlistRouter.get("/verify", rateLimiter(60 * 1000, 20, "waitlist:deprecated-verify"), WaitlistController.deprecatedWaitlistFlow);
waitlistRouter.post(
  "/verify/confirm",
  rateLimiter(60 * 1000, 20, "waitlist:deprecated-confirm"),
  express.urlencoded({ extended: false, limit: "32kb" }),
  WaitlistController.deprecatedWaitlistFlow
);
waitlistRouter.post(
  "/claim/request",
  rateLimiter(60 * 1000, 20, "waitlist:deprecated-claim-request"),
  WaitlistController.deprecatedWaitlistFlow
);
waitlistRouter.post(
  "/claim",
  rateLimiter(60 * 1000, 20, "waitlist:deprecated-claim"),
  WaitlistController.deprecatedWaitlistFlow
);

export const meThemeEntitlementsRouter = Router();

meThemeEntitlementsRouter.get(
  "/theme-entitlements",
  rateLimiter(60 * 1000, 60, "me:theme-entitlements"),
  authenticate,
  WaitlistController.getMyThemeEntitlements
);

export default waitlistRouter;

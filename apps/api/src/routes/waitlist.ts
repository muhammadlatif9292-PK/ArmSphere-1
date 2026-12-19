import express, { Router } from "express";
import { WaitlistController } from "../controllers/waitlist.js";
import { authenticate } from "../middlewares/auth.js";
import { rateLimiter } from "../middlewares/security.js";

export const waitlistRouter = Router();

// Public waitlist signup (strictly rate-limited, anti-enumeration 202)
waitlistRouter.post("/", rateLimiter(60 * 1000, 10, "waitlist:join"), WaitlistController.join);

// Email-scanner-safe verification: GET renders confirmation page only; POST consumes token.
waitlistRouter.get("/verify", rateLimiter(60 * 1000, 30, "waitlist:verify-preview"), WaitlistController.previewVerification);
waitlistRouter.post(
  "/verify/confirm",
  rateLimiter(60 * 1000, 20, "waitlist:verify-confirm"),
  express.urlencoded({ extended: false, limit: "32kb" }),
  WaitlistController.confirmVerification
);

// Authenticated claim endpoints (requires valid one-time claim token sent to verified email)
waitlistRouter.post(
  "/claim/request",
  rateLimiter(60 * 1000, 5, "waitlist:claim-request"),
  authenticate,
  WaitlistController.requestClaim
);
waitlistRouter.post(
  "/claim",
  rateLimiter(60 * 1000, 10, "waitlist:claim"),
  authenticate,
  WaitlistController.claim
);

export const meThemeEntitlementsRouter = Router();

meThemeEntitlementsRouter.get(
  "/theme-entitlements",
  rateLimiter(60 * 1000, 60, "me:theme-entitlements"),
  authenticate,
  WaitlistController.getMyThemeEntitlements
);

export default waitlistRouter;

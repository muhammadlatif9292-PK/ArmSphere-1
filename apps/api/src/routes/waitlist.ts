import express, { Router } from "express";
import { WaitlistController } from "../controllers/waitlist.js";
import { authenticate } from "../middlewares/auth.js";
import { rateLimiter } from "../middlewares/security.js";

export const waitlistRouter = Router();

// Public waitlist signup (strictly rate-limited, anti-enumeration 202)
waitlistRouter.post("/", rateLimiter(60 * 1000, 10), WaitlistController.join);

// Email-scanner-safe verification: GET renders confirmation page only; POST consumes token.
waitlistRouter.get("/verify", rateLimiter(60 * 1000, 30), WaitlistController.previewVerification);
waitlistRouter.post(
  "/verify/confirm",
  rateLimiter(60 * 1000, 20),
  express.urlencoded({ extended: false, limit: "32kb" }),
  WaitlistController.confirmVerification
);

// Authenticated claim endpoints (requires valid one-time claim token sent to verified email)
waitlistRouter.post(
  "/claim/request",
  authenticate,
  rateLimiter(60 * 1000, 5),
  WaitlistController.requestClaim
);
waitlistRouter.post(
  "/claim",
  authenticate,
  rateLimiter(60 * 1000, 10),
  WaitlistController.claim
);

export const meThemeEntitlementsRouter = Router();

meThemeEntitlementsRouter.get(
  "/theme-entitlements",
  authenticate,
  WaitlistController.getMyThemeEntitlements
);

export default waitlistRouter;

import { Request, Response, NextFunction } from "express";
import { z } from "zod";
import { uuidString } from '../utils/validators.js';
import { AuthService } from "../services/auth.js";
import { UserRole } from "@armsphere/types";
import { BadRequestError, UnauthorizedError } from "@armsphere/core";
import { MFAService } from "../services/mfa.js";
import { SocialAuthService } from "../services/socialAuth.js";
import { UserRoleService } from "../services/userRole.js";
import env from "../config/env.js";

const ApplyRoleSchema = z.object({
  role: z.nativeEnum(UserRole),
  targetIssuerType: z.enum(["ARMSPHERE", "ORGANIZATION", "TEAM"]).optional(),
  targetOrganizationId: uuidString({ message: "Please select a valid organization." }).optional(),
  targetTeamId: uuidString({ message: "Please select a valid team." }).optional(),
  experienceDetails: z.string().optional(),
  certificationNumber: z.string().optional(),
  documents: z.any().optional(),
});

// Define strict Zod validation schemas
const RegisterSchema = z.object({
  email: z.string().email({ message: "Invalid email address format." }),
  username: z.string().min(3, { message: "Username must be at least 3 characters long." }).max(50),
  password: z.string().min(8, { message: "Password must be at least 8 characters long." }),
  fullName: z.string().min(2, { message: "Full name must be at least 2 characters long." }),
  role: z.union([
    z.nativeEnum(UserRole),
    z.undefined(),
    z.null(),
  ]).optional().transform(() => UserRole.ATHLETE),
});

const LoginSchema = z.object({
  email: z.string().email({ message: "Invalid email address format." }),
  password: z.string().min(1, { message: "Password is required." }),
  mfaCode: z.string().length(6).optional(),
});

const RefreshSchema = z.object({
  refreshToken: z.string().min(1, { message: "Refresh token is required." }),
});

function extractClientIp(req: Request): string {
  const cfIp = req.headers["cf-connecting-ip"];
  const xRealIp = req.headers["x-real-ip"];
  const xForwardedFor = req.headers["x-forwarded-for"];
  let raw = "";
  if (typeof cfIp === "string" && cfIp.trim()) {
    raw = cfIp.trim();
  } else if (typeof xForwardedFor === "string" && xForwardedFor.trim()) {
    raw = xForwardedFor.split(",")[0].trim();
  } else if (Array.isArray(xForwardedFor) && xForwardedFor.length > 0) {
    raw = String(xForwardedFor[0]).split(",")[0].trim();
  } else if (typeof xRealIp === "string" && xRealIp.trim()) {
    raw = xRealIp.trim();
  } else {
    raw = req.ip || req.socket?.remoteAddress || "";
  }
  return raw.replace(/^::ffff:/i, "").trim() || "unknown-ip";
}

function parseHeaderNumber(value: string | string[] | undefined): number | null {
  const raw = Array.isArray(value) ? value[0] : value;
  if (!raw) return null;
  const num = Number(raw);
  return Number.isFinite(num) ? num : null;
}

function parseHeaderString(value: string | string[] | undefined): string | null {
  const raw = Array.isArray(value) ? value[0] : value;
  if (!raw || !raw.trim()) return null;
  try {
    return decodeURIComponent(raw.trim());
  } catch {
    return raw.trim();
  }
}

function extractGeoHint(req: Request) {
  const lat =
    parseHeaderNumber(req.headers["cf-iplatitude"]) ??
    parseHeaderNumber(req.headers["x-vercel-ip-latitude"]);
  const lon =
    parseHeaderNumber(req.headers["cf-iplongitude"]) ??
    parseHeaderNumber(req.headers["x-vercel-ip-longitude"]);
  const city =
    parseHeaderString(req.headers["cf-ipcity"]) ??
    parseHeaderString(req.headers["x-vercel-ip-city"]);
  const country =
    parseHeaderString(req.headers["cf-ipcountry"]) ??
    parseHeaderString(req.headers["x-vercel-ip-country"]);

  if (lat === null && lon === null && !city && !country) {
    return undefined;
  }
  return { lat, lon, city, country };
}

function getPrimaryCorsOrigin(): string {
  const first = (env.CORS_ORIGIN || "https://armsphere.com")
    .split(",")
    .map((o) => o.trim())
    .find(Boolean);
  return (first || "https://armsphere.com").replace(/\/+$/, "");
}

export class AuthController {
  /**
   * Handles user registration POST /auth/register
   */
  static async register(req: Request, res: Response, next: NextFunction) {
    try {
      const parsed = RegisterSchema.safeParse(req.body);
      if (!parsed.success) {
        throw parsed.error;
      }

      const user = await AuthService.register({
        email: parsed.data.email,
        username: parsed.data.username,
        passwordPlain: parsed.data.password,
        fullName: parsed.data.fullName,
        role: parsed.data.role,
      }, {
        ipAddress: extractClientIp(req),
        userAgent: req.headers["user-agent"],
      });

      res.status(201).json({
        success: true,
        data: user,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * Handles user login POST /auth/login
   */
  static async login(req: Request, res: Response, next: NextFunction) {
    try {
      const parsed = LoginSchema.safeParse(req.body);
      if (!parsed.success) {
        throw parsed.error;
      }

      const result = await AuthService.login(
        parsed.data.email,
        parsed.data.password,
        {
          ipAddress: extractClientIp(req),
          userAgent: req.headers["user-agent"],
          acceptLanguage: typeof req.headers["accept-language"] === "string" ? req.headers["accept-language"] : "",
          geoHint: extractGeoHint(req),
          mfaCode: parsed.data.mfaCode,
        }
      );

      if (result.mfaRequired) {
        return res.status(200).json({
          success: true,
          mfaRequired: true,
          data: {
            userId: result.userId,
            message: result.message,
          },
        });
      }

      // Optionally set the refresh token in an HttpOnly secure cookie for enhanced browser security
      res.cookie("refreshToken", result.refreshToken, {
        httpOnly: true,
        secure: process.env.NODE_ENV === "production",
        sameSite: "strict",
        maxAge: 30 * 24 * 60 * 60 * 1000, // 30 Days
      });

      res.status(200).json({
        success: true,
        data: {
          user: result.user,
          accessToken: result.accessToken,
          refreshToken: result.refreshToken, // Included in response for cross-environment ease
        },
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * Handles session rotation POST /auth/refresh
   */
  static async refresh(req: Request, res: Response, next: NextFunction) {
    try {
      // Allow receiving token in body or HttpOnly cookie
      const tokenInBody = req.body.refreshToken;
      const tokenInCookie = req.cookies?.refreshToken;
      const token = tokenInBody || tokenInCookie;

      const parsed = RefreshSchema.safeParse({ refreshToken: token });
      if (!parsed.success) {
        throw parsed.error;
      }

      const result = await AuthService.rotateSession(parsed.data.refreshToken, {
        ipAddress: extractClientIp(req),
        userAgent: req.headers["user-agent"],
      });

      res.cookie("refreshToken", result.refreshToken, {
        httpOnly: true,
        secure: process.env.NODE_ENV === "production",
        sameSite: "strict",
        maxAge: 30 * 24 * 60 * 60 * 1000,
      });

      res.status(200).json({
        success: true,
        data: {
          accessToken: result.accessToken,
          refreshToken: result.refreshToken,
        },
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * Handles session revocation POST /auth/logout
   */
  static async logout(req: Request, res: Response, next: NextFunction) {
    try {
      const token = req.body.refreshToken || req.cookies?.refreshToken;
      if (token) {
        await AuthService.revokeSession(token, req.user?.id || "");
      }

      res.clearCookie("refreshToken");
      res.status(200).json({
        success: true,
        data: { message: "Session successfully terminated." },
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * Handles profile lookup GET /auth/me
   */
  static async me(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) {
        throw new BadRequestError("User context not available.");
      }

      const profile = await AuthService.getUserProfile(req.user.id);

      res.status(200).json({
        success: true,
        data: profile,
      });
    } catch (error) {
      next(error);
    }
  }

  // --- DEVICE & SESSION MANAGEMENT ---

  /**
   * Handles account deletion DELETE /auth/me (Phase 12 store readiness).
   */
  static async deleteAccount(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) throw new BadRequestError("User not logged in.");
      const result = await AuthService.deleteAccount(req.user.id, {
        ipAddress: req.ip,
        userAgent: req.get("user-agent") || "",
      });
      res.clearCookie("refreshToken");
      res.status(200).json({
        success: true,
        data: result,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * GET /auth/sessions - Get active user sessions
   */
  static async getSessions(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) throw new BadRequestError("User not logged in.");
      const sessions = await AuthService.getActiveSessions(req.user.id);
      res.status(200).json({
        success: true,
        data: sessions,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /auth/sessions/:id/revoke - Revoke specific session
   */
  static async revokeSession(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) throw new BadRequestError("User not logged in.");
      const { id } = req.params;
      const result = await AuthService.revokeSessionById(req.user.id, id);
      res.status(200).json({
        success: true,
        data: result,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /auth/sessions/revoke-others - Revoke all other sessions
   */
  static async revokeOtherSessions(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) throw new BadRequestError("User not logged in.");
      const activeToken = req.body.refreshToken || req.cookies?.refreshToken || "";
      const result = await AuthService.revokeOtherSessions(req.user.id, activeToken);
      res.status(200).json({
        success: true,
        data: result,
      });
    } catch (error) {
      next(error);
    }
  }

  // --- MULTI-FACTOR AUTHENTICATION ---

  /**
   * POST /auth/mfa/setup - Initiate MFA setup
   */
  static async setupMFA(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) throw new BadRequestError("User not logged in.");
      const result = await AuthService.setupMFA(req.user.id);
      res.status(200).json({
        success: true,
        data: result,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /auth/mfa/verify - Verify TOTP (Enable MFA or complete login challenge)
   */
  static async verifyMFA(req: Request, res: Response, next: NextFunction) {
    try {
      const { code, userId, rememberDevice } = req.body;
      if (!code) throw new BadRequestError("Verification code is required.");

      // Flow 1: If user is logged in (has Bearer token), verify and enable MFA
      if (req.user) {
        const result = await AuthService.enableMFA(req.user.id, code);
        return res.status(200).json({
          success: true,
          data: result,
        });
      }

      // Flow 2: If user is NOT logged in, they are verifying as part of login challenge
      if (!userId) {
        throw new BadRequestError("User ID is required when verifying without active session.");
      }

      // Existence check: rejects unknown challenge identities before TOTP verification.
      await AuthService.getUserProfile(userId);
      const verified = await MFAService.verifyTOTP(userId, code);
      if (!verified) {
        throw new UnauthorizedError("The Multi-Factor authentication code provided is invalid.");
      }

      // Complete authentication directly from the challenge identity. The password
      // factor was already proven when the MFA challenge was issued; calling login
      // with an empty password here always fails and strands MFA-enrolled users.
      const result = await AuthService.completeMfaLogin(userId, {
        ipAddress: req.ip,
        userAgent: req.headers["user-agent"],
        rememberDevice: !!rememberDevice,
      });

      // Optionally set trusted device cookie
      if (result.deviceTrustToken) {
        res.cookie("deviceTrustToken", result.deviceTrustToken, {
          httpOnly: true,
          secure: process.env.NODE_ENV === "production",
          sameSite: "strict",
          maxAge: 30 * 24 * 60 * 60 * 1000, // 30 Days
        });
      }

      res.status(200).json({
        success: true,
        data: {
          user: result.user,
          accessToken: result.accessToken,
          refreshToken: result.refreshToken,
          deviceTrustToken: result.deviceTrustToken,
        },
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /auth/mfa/disable - Disable MFA
   */
  static async disableMFA(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) throw new BadRequestError("User not logged in.");
      const { code } = req.body;
      if (!code) throw new BadRequestError("Verification code is required to disable MFA.");
      const result = await AuthService.disableMFA(req.user.id, code);
      res.status(200).json({
        success: true,
        data: result,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /auth/mfa/recovery - Recover MFA using primary password and backup recovery code
   */
  static async recoveryMFA(req: Request, res: Response, next: NextFunction) {
    try {
      const email = req.body?.email;
      const password = req.body?.password ?? req.body?.passwordPlain;
      const recoveryCode = req.body?.recoveryCode;

      if (!email || !password || !recoveryCode) {
        throw new BadRequestError("Email, password, and backup recovery code are required.");
      }

      const recoveryResult = await MFAService.recoverMFA(
        String(email),
        String(password),
        String(recoveryCode)
      );

      // Issue a session directly from the verified recovery identity only AFTER
      // both primary password and recovery code have been successfully verified.
      const loginResult = await AuthService.completeMfaLogin(recoveryResult.userId, {
        ipAddress: req.ip,
        userAgent: req.headers["user-agent"],
      });

      res.status(200).json({
        success: true,
        data: {
          message: "Account recovered successfully.",
          user: loginResult.user,
          accessToken: loginResult.accessToken,
          refreshToken: loginResult.refreshToken,
        },
      });
    } catch (error) {
      next(error);
    }
  }

  // --- SOCIAL AUTHENTICATION ---

  /**
   * GET /auth/google - Redirect to Google OAuth consent screen
   */
  static async googleLogin(req: Request, res: Response, next: NextFunction) {
    try {
      const platform = req.query.platform === "mobile" ? "mobile" : "web";
      const state = SocialAuthService.createOAuthState("google", platform);

      const callbackUrl = `${req.protocol}://${req.get("host")}/api/v1/auth/google/callback?platform=${platform}`;
      const url = SocialAuthService.getGoogleAuthUrl(state, callbackUrl);

      if (req.query.redirect === "true") {
        return res.redirect(url);
      }

      res.status(200).json({
        success: true,
        data: { url, state },
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * GET /auth/google/callback - Process Google OAuth callback
   */
  static async googleCallback(req: Request, res: Response, next: NextFunction) {
    try {
      const code = (req.query.code as string) || "";
      const rawState = typeof req.query.state === "string" ? req.query.state : undefined;
      const stateCheck = SocialAuthService.verifyOAuthState(rawState, "google");

      if (!stateCheck.valid && env.NODE_ENV === "production") {
        throw new BadRequestError(`Invalid OAuth state: ${stateCheck.reason}`);
      }

      const platform = stateCheck.valid
        ? stateCheck.platform
        : req.query.platform === "mobile"
          ? "mobile"
          : "web";

      const callbackUrl = `${req.protocol}://${req.get("host")}/api/v1/auth/google/callback?platform=${platform}`;
      const profile = await SocialAuthService.exchangeGoogleCode(code, callbackUrl);

      const result = await SocialAuthService.authenticateSocialProfile(profile, {
        ipAddress: extractClientIp(req),
        userAgent: req.headers["user-agent"],
      });

      // Handle mobile client deep-linking
      if (platform === "mobile" || req.query.mobile === "true") {
        const deepLink = SocialAuthService.getMobileDeepLink(result.accessToken, result.refreshToken);
        return res.redirect(deepLink);
      }

      // Handle standard web redirect with tokens
      const redirectUrl = `${getPrimaryCorsOrigin()}/auth/callback?accessToken=${encodeURIComponent(
        result.accessToken
      )}&refreshToken=${encodeURIComponent(result.refreshToken)}`;

      res.redirect(redirectUrl);
    } catch (error) {
      next(error);
    }
  }

  /**
   * GET /auth/apple - Redirect to Apple OAuth consent screen
   */
  static async appleLogin(req: Request, res: Response, next: NextFunction) {
    try {
      const platform = req.query.platform === "mobile" ? "mobile" : "web";
      const state = SocialAuthService.createOAuthState("apple", platform);

      const callbackUrl = `${req.protocol}://${req.get("host")}/api/v1/auth/apple/callback?platform=${platform}`;
      const url = SocialAuthService.getAppleAuthUrl(state, callbackUrl);

      if (req.query.redirect === "true") {
        return res.redirect(url);
      }

      res.status(200).json({
        success: true,
        data: { url, state },
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST/GET /auth/apple/callback - Process Apple OAuth callback
   */
  static async appleCallback(req: Request, res: Response, next: NextFunction) {
    try {
      // Apple callback params can be in body (Form POST) or query
      const code = (req.body?.code as string) || (req.query?.code as string) || "";
      const rawState =
        (typeof req.body?.state === "string" && req.body.state) ||
        (typeof req.query?.state === "string" && req.query.state) ||
        undefined;
      const stateCheck = SocialAuthService.verifyOAuthState(rawState, "apple");

      if (!stateCheck.valid && env.NODE_ENV === "production") {
        throw new BadRequestError(`Invalid OAuth state: ${stateCheck.reason}`);
      }

      const platform = stateCheck.valid
        ? stateCheck.platform
        : req.query?.platform === "mobile"
          ? "mobile"
          : "web";

      const callbackUrl = `${req.protocol}://${req.get("host")}/api/v1/auth/apple/callback?platform=${platform}`;
      const profile = await SocialAuthService.exchangeAppleCode(code, callbackUrl);

      const result = await SocialAuthService.authenticateSocialProfile(profile, {
        ipAddress: extractClientIp(req),
        userAgent: req.headers["user-agent"],
      });

      // Handle mobile client deep-linking
      if (platform === "mobile" || req.query?.mobile === "true") {
        const deepLink = SocialAuthService.getMobileDeepLink(result.accessToken, result.refreshToken);
        return res.redirect(deepLink);
      }

      const redirectUrl = `${getPrimaryCorsOrigin()}/auth/callback?accessToken=${encodeURIComponent(
        result.accessToken
      )}&refreshToken=${encodeURIComponent(result.refreshToken)}`;

      res.redirect(redirectUrl);
    } catch (error) {
      next(error);
    }
  }

  // --- PASSWORD RESET & EMAIL VERIFICATION ---

  /**
   * POST /auth/password-reset/request - Request password reset token
   */
  static async requestPasswordReset(req: Request, res: Response, next: NextFunction) {
    try {
      const { email } = req.body;
      if (!email) throw new BadRequestError("Email address is required.");
      const result = await AuthService.requestPasswordReset(email);
      res.status(200).json({
        success: true,
        data: result,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /auth/password-reset/reset - Reset password using token
   */
  static async resetPassword(req: Request, res: Response, next: NextFunction) {
    try {
      const { token, password } = req.body;
      if (!token || !password) throw new BadRequestError("Token and new password are required.");
      const result = await AuthService.resetPassword(token, password);
      res.status(200).json({
        success: true,
        data: result,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /auth/verify-email/request - Request verification link
   */
  static async requestEmailVerification(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) throw new BadRequestError("User not logged in.");
      const result = await AuthService.requestEmailVerification(req.user.id);
      res.status(200).json({
        success: true,
        data: result,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /auth/verify-email/confirm - Confirm verification using token
   */
  static async verifyEmail(req: Request, res: Response, next: NextFunction) {
    try {
      const { token } = req.body;
      if (!token) throw new BadRequestError("Verification token is required.");
      const result = await AuthService.verifyEmail(token);
      res.status(200).json({
        success: true,
        data: result,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * GET /auth/roles - Returns verified roles, grants, and pending applications
   */
  static async getUserRoles(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) throw new UnauthorizedError("User is not authenticated.");
      const result = await UserRoleService.getUserRolesOverview(req.user.id);
      res.status(200).json({
        success: true,
        data: result,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /auth/roles/apply - Submit application for an additional role
   */
  static async applyRole(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) throw new UnauthorizedError("User is not authenticated.");
      const parsed = ApplyRoleSchema.safeParse(req.body);
      if (!parsed.success) {
        throw parsed.error;
      }
      const application = await UserRoleService.applyForRole(
        req.user.id,
        parsed.data.role,
        {
          targetIssuerType: parsed.data.targetIssuerType,
          targetOrganizationId: parsed.data.targetOrganizationId,
          targetTeamId: parsed.data.targetTeamId,
          experienceDetails: parsed.data.experienceDetails,
          certificationNumber: parsed.data.certificationNumber,
          documents: parsed.data.documents,
        }
      );
      res.status(201).json({
        success: true,
        data: application,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * GET /auth/roles/applications - Get current user's role applications
   */
  static async getUserApplications(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) throw new UnauthorizedError("User is not authenticated.");
      const applications = await UserRoleService.getUserApplications(req.user.id);
      res.status(200).json({
        success: true,
        data: applications,
      });
    } catch (error) {
      next(error);
    }
  }
}

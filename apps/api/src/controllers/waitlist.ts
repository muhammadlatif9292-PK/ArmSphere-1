import { Request, Response, NextFunction } from "express";
import { z } from "zod";
import { UnauthorizedError } from "@armsphere/core";
import { uuidString } from "../utils/validators.js";
import {
  PREMIUM_THEME_ID,
  WAITLIST_ROLE_INTERESTS,
  WAITLIST_STATUSES,
  WaitlistService,
} from "../services/waitlist.js";

const LaunchInterestSubmitSchema = z.object({
  email: z.string().trim().email("Please enter a valid email address.").max(320),
  // Honeypot anti-spam field — legitimate users never fill this.
  website: z.string().max(200).optional().nullable(),
});

const AdminListLaunchInterestQuerySchema = z.object({
  search: z.string().trim().max(120).optional(),
  limit: z.coerce.number().int().min(1).max(200).optional(),
  cursor: z.string().trim().min(1).max(256).optional(),
});

const JoinWaitlistSchema = z.object({
  email: z.string().trim().email("Please enter a valid email address.").max(320),
  displayName: z.string().trim().max(120).optional().nullable(),
  roleInterest: z.enum(WAITLIST_ROLE_INTERESTS).optional().nullable(),
  consentMarketing: z.boolean().optional().default(false),
  publicDisplayOptIn: z.boolean().optional().default(false),
});

const ConfirmTokenSchema = z.object({
  token: z.string().trim().min(1, "Verification token is required.").max(128),
  consentMarketing: z
    .union([z.boolean(), z.enum(["true", "false", "on", "1", "0"])])
    .transform((v) => v === true || v === "true" || v === "on" || v === "1")
    .optional(),
  publicDisplayOptIn: z
    .union([z.boolean(), z.enum(["true", "false", "on", "1", "0"])])
    .transform((v) => v === true || v === "true" || v === "on" || v === "1")
    .optional(),
  consentSubmitted: z
    .union([z.boolean(), z.enum(["true", "false", "1"])])
    .transform((v) => v === true || v === "true" || v === "1")
    .optional(),
});

const ClaimSchema = z.object({
  claimToken: z.string().trim().min(1, "Claim token is required.").max(128),
});

const AdminListEntriesQuerySchema = z.object({
  status: z.enum(WAITLIST_STATUSES).optional(),
  founder: z
    .enum(["true", "false"])
    .transform((v) => v === "true")
    .optional(),
  publicDisplayOptIn: z
    .enum(["true", "false"])
    .transform((v) => v === "true")
    .optional(),
  search: z.string().trim().max(120).optional(),
  limit: z.coerce.number().int().min(1).max(200).optional(),
  offset: z.coerce.number().int().min(0).optional(),
});

const AdminUpdateCampaignSchema = z.object({
  enabled: z.boolean().optional(),
  launchAtUtc: z.string().datetime({ offset: true }).nullable().optional(),
  founderCap: z.number().int().min(1).max(10000).optional(),
  launchWindowDays: z.number().int().min(1).max(365).optional(),
  reason: z.string().trim().min(3, "An audit reason (at least 3 characters) is required.").max(500),
});

const AdminCorrectEntrySchema = z.object({
  status: z.enum(["pending_verification", "rejected"]).optional(),
  displayName: z.string().trim().max(120).nullable().optional(),
  publicDisplayOptIn: z.boolean().optional(),
  reason: z.string().trim().min(5, "An audit reason (at least 5 characters) is required.").max(500),
});

const AdminGrantEntitlementSchema = z.object({
  userId: uuidString("Valid userId UUID is required."),
  themeId: z.literal(PREMIUM_THEME_ID),
  reason: z.string().trim().min(5, "An audit reason (at least 5 characters) is required.").max(500),
});

const AdminRevokeEntitlementSchema = z.object({
  userId: uuidString("Valid userId UUID is required."),
  themeId: z.literal(PREMIUM_THEME_ID),
  reason: z.string().trim().min(5, "An audit reason (at least 5 characters) is required.").max(500),
  confirmFounderRevoke: z.boolean().optional().default(false),
});

function escapeHtml(value: string): string {
  return value
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function setTokenPageHeaders(res: Response): void {
  res.setHeader("Cache-Control", "no-store");
  res.setHeader("Referrer-Policy", "no-referrer");
  res.setHeader("X-Robots-Tag", "noindex, nofollow");
}

function wantsJson(req: Request): boolean {
  const accept = (req.headers.accept || "").toLowerCase();
  const contentType = (req.headers["content-type"] || "").toLowerCase();
  if (contentType.includes("application/json")) return true;
  if (accept.includes("application/json") && !accept.includes("text/html")) return true;
  return false;
}

function renderHtmlPage(title: string, bodyHtml: string): string {
  return [
    "<!doctype html>",
    "<html lang=\"en\">",
    "<head>",
    "<meta charset=\"utf-8\" />",
    "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\" />",
    `<title>${escapeHtml(title)} — ArmSphere</title>`,
    "<style>",
    "body{font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;background:#0b0d10;color:#f3f4f6;margin:0;display:flex;min-height:100vh;align-items:center;justify-content:center;padding:24px;}",
    ".card{max-width:460px;width:100%;background:#14181f;border:1px solid #262c36;border-radius:12px;padding:32px;box-sizing:border-box;}",
    "h1{font-size:22px;margin:0 0 12px;letter-spacing:-0.01em;}",
    "p{color:#b8c0cc;line-height:1.5;margin:0 0 20px;font-size:15px;}",
    "button{width:100%;background:#d4a359;color:#0b0d10;border:0;border-radius:8px;padding:12px 16px;font-weight:700;font-size:15px;cursor:pointer;}",
    "button:hover{background:#e1b570;}",
    ".badge{display:inline-block;padding:6px 12px;border-radius:999px;background:#232833;color:#e5c185;font-weight:600;font-size:13px;margin-bottom:16px;}",
    "</style>",
    "</head>",
    "<body>",
    `<main class="card">${bodyHtml}</main>`,
    "</body>",
    "</html>",
  ].join("");
}

export class WaitlistController {
  /**
   * POST /api/v1/launch-interest (public, no email verification, no account creation)
   */
  static async submitLaunchInterest(req: Request, res: Response, next: NextFunction) {
    try {
      const parsed = LaunchInterestSubmitSchema.safeParse(req.body);
      if (!parsed.success) {
        throw parsed.error;
      }
      const data = await WaitlistService.submitLaunchInterest(parsed.data);
      return res.status(202).json({ success: true, data });
    } catch (error) {
      return next(error);
    }
  }

  /**
   * GET /api/v1/launch-interest/count (public, rounded-down increments of 5, 15m cache — zero PII)
   */
  static async getLaunchInterestCount(req: Request, res: Response, next: NextFunction) {
    try {
      res.setHeader("Cache-Control", "public, max-age=900, s-maxage=900");
      const data = await WaitlistService.getLaunchInterestCount();
      return res.status(200).json({ success: true, data });
    } catch (error) {
      return next(error);
    }
  }

  /**
   * GET /admin/launch-interest (owner/admin only)
   */
  static async adminListLaunchInterest(req: Request, res: Response, next: NextFunction) {
    try {
      res.setHeader("Cache-Control", "no-store");
      const parsed = AdminListLaunchInterestQuerySchema.safeParse(req.query);
      if (!parsed.success) {
        throw parsed.error;
      }
      const data = await WaitlistService.adminListLaunchInterest(parsed.data);
      return res.status(200).json({ success: true, data });
    } catch (error) {
      return next(error);
    }
  }

  /**
   * GET /admin/launch-interest/export (owner-only CSV export)
   */
  static async adminExportLaunchInterestCsv(req: Request, res: Response, next: NextFunction) {
    try {
      res.setHeader("Cache-Control", "no-store");
      res.setHeader("Content-Type", "text/csv; charset=utf-8");
      res.setHeader("Content-Disposition", 'attachment; filename="armsphere-launch-interest.csv"');
      const csv = await WaitlistService.adminExportLaunchInterestCsv();
      return res.status(200).send(csv);
    } catch (error) {
      return next(error);
    }
  }

  /**
   * Deprecated legacy public waitlist endpoint (410 Gone).
   * Preserves service internals for historical records while deactivating the public cohort/verification flow.
   */
  static async deprecatedWaitlistFlow(req: Request, res: Response) {
    setTokenPageHeaders(res);
    const message =
      "This waitlist verification flow has been retired. Express interest directly at POST /api/v1/launch-interest.";
    if (wantsJson(req) || req.method === "POST") {
      return res.status(410).json({
        success: false,
        code: "WAITLIST_FLOW_DEPRECATED",
        message,
      });
    }
    return res
      .status(410)
      .type("html")
      .send(renderHtmlPage("Waitlist Simplified", `<h1>Waitlist simplified</h1><p>${escapeHtml(message)}</p>`));
  }

  /**
   * POST /waitlist (legacy public)
   */
  static async join(req: Request, res: Response, next: NextFunction) {
    try {
      const parsed = JoinWaitlistSchema.safeParse(req.body);
      if (!parsed.success) {
        throw parsed.error;
      }
      const data = await WaitlistService.joinWaitlist(parsed.data);
      return res.status(202).json({ success: true, data });
    } catch (error) {
      return next(error);
    }
  }

  /**
   * GET /waitlist/verify?token=... (public, email-scanner safe — strictly read-only)
   */
  static async previewVerification(req: Request, res: Response, next: NextFunction) {
    try {
      setTokenPageHeaders(res);
      const rawToken = typeof req.query.token === "string" ? req.query.token.trim() : "";
      const preview = await WaitlistService.previewVerificationToken(rawToken);

      if (wantsJson(req)) {
        const status =
          preview.state === "pending_confirmation"
            ? 200
            : preview.state === "expired"
              ? 410
              : preview.state === "rejected"
                ? 403
                : 400;
        return res.status(status).json({
          success: preview.state === "pending_confirmation",
          data: {
            state: preview.state,
            requiresPostConfirmation: preview.state === "pending_confirmation",
          },
        });
      }

      if (preview.state === "pending_confirmation") {
        const actionPath = req.baseUrl.startsWith("/api/v1")
          ? "/api/v1/waitlist/verify/confirm"
          : "/waitlist/verify/confirm";
        const marketingChecked = preview.consentMarketing ? " checked" : "";
        const publicWallChecked = preview.publicDisplayOptIn ? " checked" : "";
        const html = renderHtmlPage(
          "Confirm Waitlist Email",
          [
            "<h1>Confirm your ArmSphere waitlist spot</h1>",
            "<p>Click the button below to verify your email address and receive your waitlist position. Opening this link alone does not confirm your spot.</p>",
            `<form method="POST" action="${escapeHtml(actionPath)}">`,
            `<input type="hidden" name="token" value="${escapeHtml(rawToken.toLowerCase())}" />`,
            "<input type=\"hidden\" name=\"consentSubmitted\" value=\"1\" />",
            "<label style=\"display:flex;gap:8px;align-items:flex-start;margin:0 0 10px;font-size:13px;color:#cbd5e1;\">",
            `<input type="checkbox" name="consentMarketing" value="true"${marketingChecked} />`,
            "<span>Email me launch updates and early-access instructions.</span></label>",
            "<label style=\"display:flex;gap:8px;align-items:flex-start;margin:0 0 18px;font-size:13px;color:#cbd5e1;\">",
            `<input type="checkbox" name="publicDisplayOptIn" value="true"${publicWallChecked} />`,
            "<span>Allow my display name on the opt-in Founder wall if I qualify.</span></label>",
            "<button type=\"submit\">Confirm Email &amp; Reserve Spot</button>",
            "</form>",
          ].join("")
        );
        return res.status(200).type("html").send(html);
      }

      if (preview.state === "expired") {
        return res
          .status(410)
          .type("html")
          .send(
            renderHtmlPage(
              "Link Expired",
              "<h1>Verification link expired</h1><p>This link has expired. Submit your email again on the ArmSphere waitlist to receive a fresh confirmation link.</p>"
            )
          );
      }

      if (preview.state === "rejected") {
        return res
          .status(403)
          .type("html")
          .send(
            renderHtmlPage(
              "Unable to Verify",
              "<h1>Unable to verify this entry</h1><p>This waitlist entry is not eligible for verification.</p>"
            )
          );
      }

      return res
        .status(400)
        .type("html")
        .send(
          renderHtmlPage(
            "Invalid Link",
            "<h1>Verification link invalid or already used</h1><p>Please check that you opened the latest confirmation email, or request a new verification link.</p>"
          )
        );
    } catch (error) {
      return next(error);
    }
  }

  /**
   * POST /waitlist/verify/confirm (public, consumes verification token atomically)
   */
  static async confirmVerification(req: Request, res: Response, next: NextFunction) {
    try {
      setTokenPageHeaders(res);
      const parsed = ConfirmTokenSchema.safeParse(req.body);
      if (!parsed.success) {
        if (wantsJson(req)) {
          throw parsed.error;
        }
        return res
          .status(400)
          .type("html")
          .send(
            renderHtmlPage(
              "Invalid Request",
              "<h1>Missing verification token</h1><p>Please open the link from your verification email again.</p>"
            )
          );
      }

      const consentChoices = parsed.data.consentSubmitted
        ? {
            consentMarketing: Boolean(parsed.data.consentMarketing),
            publicDisplayOptIn: Boolean(parsed.data.publicDisplayOptIn),
          }
        : {
            ...(parsed.data.consentMarketing !== undefined
              ? { consentMarketing: parsed.data.consentMarketing }
              : {}),
            ...(parsed.data.publicDisplayOptIn !== undefined
              ? { publicDisplayOptIn: parsed.data.publicDisplayOptIn }
              : {}),
          };

      const result = await WaitlistService.confirmVerificationToken(parsed.data.token, consentChoices);

      if (wantsJson(req)) {
        return res.status(200).json({ success: true, data: result });
      }

      const windowDays = "launchWindowDays" in result ? result.launchWindowDays : 30;
      const badgeText =
        result.founder && result.founderBadgeLabel
          ? result.founderBadgeLabel
          : result.cohort === "standard"
            ? `Waitlist Confirmed · Position #${result.position}`
            : `Launch Wave Eligible · Position #${result.position}`;
      const detailText = result.founder
        ? "Your email is verified. When launch opens, claim your spot with this email address to unlock the permanent Forged Mythic theme and your numbered Founder badge."
        : result.cohort === "standard"
          ? "Your email is verified and your waitlist place is recorded. The early-access Launch Wave window has closed, so accounts receive the Classic Arena theme."
          : `Your email is verified and your waitlist place is saved. Claim your spot within the ${windowDays}-day Launch Wave window after launch to unlock the permanent Forged Mythic theme.`;

      return res
        .status(200)
        .type("html")
        .send(
          renderHtmlPage(
            "Waitlist Confirmed",
            [
              `<span class="badge">${escapeHtml(badgeText)}</span>`,
              "<h1>You&apos;re on the ArmSphere waitlist</h1>",
              `<p>${escapeHtml(detailText)}</p>`,
            ].join("")
          )
        );
    } catch (error: any) {
      if (wantsJson(req)) {
        return next(error);
      }
      const status = typeof error?.status === "number" ? error.status : 400;
      const msg =
        typeof error?.message === "string"
          ? error.message
          : "This verification link is invalid or expired.";
      return res
        .status(status)
        .type("html")
        .send(
          renderHtmlPage(
            "Verification Failed",
            `<h1>Could not verify your email</h1><p>${escapeHtml(msg)}</p>`
          )
        );
    }
  }

  /**
   * POST /waitlist/claim/request (authenticated)
   */
  static async requestClaim(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) {
        throw new UnauthorizedError("Authentication is required.");
      }
      const data = await WaitlistService.requestClaimToken(req.user.id);
      return res.status(202).json({ success: true, data });
    } catch (error) {
      return next(error);
    }
  }

  /**
   * POST /waitlist/claim (authenticated)
   */
  static async claim(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) {
        throw new UnauthorizedError("Authentication is required.");
      }
      const parsed = ClaimSchema.safeParse(req.body);
      if (!parsed.success) {
        throw parsed.error;
      }
      const data = await WaitlistService.claimWaitlistEntry(req.user.id, parsed.data.claimToken);
      return res.status(200).json({ success: true, data });
    } catch (error) {
      return next(error);
    }
  }

  /**
   * GET /me/theme-entitlements (authenticated)
   */
  static async getMyThemeEntitlements(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) {
        throw new UnauthorizedError("Authentication is required.");
      }
      const data = await WaitlistService.getThemeEntitlements(req.user.id);
      return res.status(200).json({ success: true, data });
    } catch (error) {
      return next(error);
    }
  }

  // --- Admin handlers ---

  static async adminGetSummary(req: Request, res: Response, next: NextFunction) {
    try {
      const data = await WaitlistService.adminGetSummary();
      return res.status(200).json({ success: true, data });
    } catch (error) {
      return next(error);
    }
  }

  static async adminListEntries(req: Request, res: Response, next: NextFunction) {
    try {
      const parsed = AdminListEntriesQuerySchema.safeParse(req.query);
      if (!parsed.success) {
        throw parsed.error;
      }
      const data = await WaitlistService.adminListEntries(parsed.data);
      return res.status(200).json({ success: true, data });
    } catch (error) {
      return next(error);
    }
  }

  static async adminUpdateCampaign(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) {
        throw new UnauthorizedError("Authentication is required.");
      }
      const parsed = AdminUpdateCampaignSchema.safeParse(req.body);
      if (!parsed.success) {
        throw parsed.error;
      }
      const data = await WaitlistService.adminUpdateCampaign(req.user.id, parsed.data);
      return res.status(200).json({ success: true, data });
    } catch (error) {
      return next(error);
    }
  }

  static async adminResendVerification(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) {
        throw new UnauthorizedError("Authentication is required.");
      }
      const entryId = uuidString("Invalid waitlist entry ID.").parse(req.params.id);
      const data = await WaitlistService.adminResendVerification(req.user.id, entryId);
      return res.status(200).json({ success: true, data });
    } catch (error) {
      return next(error);
    }
  }

  static async adminCorrectEntry(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) {
        throw new UnauthorizedError("Authentication is required.");
      }
      const entryId = uuidString("Invalid waitlist entry ID.").parse(req.params.id);
      const parsed = AdminCorrectEntrySchema.safeParse(req.body);
      if (!parsed.success) {
        throw parsed.error;
      }
      const data = await WaitlistService.adminCorrectEntry(req.user.id, entryId, parsed.data);
      return res.status(200).json({ success: true, data });
    } catch (error) {
      return next(error);
    }
  }

  static async adminGrantThemeEntitlement(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) {
        throw new UnauthorizedError("Authentication is required.");
      }
      const parsed = AdminGrantEntitlementSchema.safeParse(req.body);
      if (!parsed.success) {
        throw parsed.error;
      }
      const data = await WaitlistService.adminGrantThemeEntitlement(req.user.id, parsed.data);
      return res.status(200).json({ success: true, data });
    } catch (error) {
      return next(error);
    }
  }

  static async adminRevokeThemeEntitlement(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) {
        throw new UnauthorizedError("Authentication is required.");
      }
      const parsed = AdminRevokeEntitlementSchema.safeParse(req.body);
      if (!parsed.success) {
        throw parsed.error;
      }
      const data = await WaitlistService.adminRevokeThemeEntitlement(req.user.id, parsed.data);
      return res.status(200).json({ success: true, data });
    } catch (error) {
      return next(error);
    }
  }
}

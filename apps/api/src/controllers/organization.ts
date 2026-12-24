import { Request, Response, NextFunction } from "express";
import { BadRequestError, ForbiddenError } from "@armsphere/core";
import { OrganizationService } from "../services/organization.js";
import { TournamentService } from "../services/tournament.js";
import { z } from "zod";

const verifyAccessSchema = z.object({
  organizationId: z.string().min(1, "Organization ID is required"),
  accessCode: z.string().min(4, "Access code must be at least 4 characters"),
});

const ADMIN_ONLY_ORG_FIELDS = new Set([
  "status",
  "verified",
  "isVerified",
  "accessCode",
  "accessCodeHash",
  "affiliation",
  "sanctioningBody",
  "isSuspended",
  "suspended",
  "pkrPaymentConfig",
  "slug",
]);

function assertNoAdminOnlyOrgFields(body: unknown) {
  if (!body || typeof body !== "object") return;
  const blocked = Object.keys(body as Record<string, unknown>).filter((key) =>
    ADMIN_ONLY_ORG_FIELDS.has(key)
  );
  if (blocked.length > 0) {
    throw new ForbiddenError(
      `Organizations cannot modify admin-controlled fields: ${blocked.join(", ")}.`,
      { code: "ORG_ADMIN_FIELD_FORBIDDEN" }
    );
  }
}

const optionalAbbreviationSchema = z
  .string()
  .trim()
  .max(16, "Short code must be 16 characters or fewer")
  .optional()
  .or(z.literal(""));

const optionalSafeWebsiteSchema = z
  .string()
  .trim()
  .max(1024)
  .refine(
    (val) => {
      if (!val) return true;
      try {
        const parsed = new URL(val);
        return parsed.protocol === "https:" || parsed.protocol === "http:";
      } catch {
        return false;
      }
    },
    { message: "Website URL must start with http:// or https://" }
  )
  .optional()
  .or(z.literal(""));

const onboardSchema = z.object({
  presidentName: z.string().trim().min(2, "President name is required"),
  foundationDate: z
    .string()
    .refine((val) => !Number.isNaN(Date.parse(val)), "Invalid foundation date")
    .transform((val) => new Date(val)),
  province: z.string().trim().min(2, "Province is required"),
  city: z.string().trim().min(2, "City is required"),
  abbreviation: optionalAbbreviationSchema,
  shortCode: optionalAbbreviationSchema,
  bio: z.string().trim().max(1500).optional().or(z.literal("")),
  description: z.string().trim().max(1500).optional().or(z.literal("")),
  contactEmail: z.string().trim().email("Invalid email address").optional().or(z.literal("")),
  contactPhone: z.string().trim().min(6, "Phone must be at least 6 characters").max(50).optional().or(z.literal("")),
  socialHandle: z.string().trim().max(160).optional().or(z.literal("")),
  socialLinks: z
    .object({
      tiktok: z.string().trim().max(300).optional().or(z.literal("")),
      youtube: z.string().trim().max(300).optional().or(z.literal("")),
      instagram: z.string().trim().max(300).optional().or(z.literal("")),
      facebook: z.string().trim().max(300).optional().or(z.literal("")),
      x: z.string().trim().max(300).optional().or(z.literal("")),
      whatsapp: z.string().trim().max(300).optional().or(z.literal("")),
      website: z.string().trim().max(500).optional().or(z.literal("")),
    })
    .optional(),
  websiteUrl: optionalSafeWebsiteSchema,
});

const updateProfileSchema = z.object({
  presidentName: z.string().trim().min(2, "President name is too short").max(255).optional(),
  foundationDate: z
    .string()
    .refine((val) => !Number.isNaN(Date.parse(val)), "Invalid foundation date")
    .transform((val) => new Date(val))
    .optional(),
  province: z.string().trim().min(2, "Province is required").max(100).optional(),
  city: z.string().trim().max(100).optional(),
  abbreviation: optionalAbbreviationSchema,
  shortCode: optionalAbbreviationSchema,
  bio: z.string().trim().max(1500).optional().or(z.literal("")),
  description: z.string().trim().max(1500).optional().or(z.literal("")),
  contactEmail: z.string().trim().email("Invalid email address").optional().or(z.literal("")),
  contactPhone: z.string().trim().max(50).optional().or(z.literal("")),
  socialHandle: z.string().trim().max(160).optional().or(z.literal("")),
  socialLinks: z
    .object({
      tiktok: z.string().trim().max(300).optional().or(z.literal("")),
      youtube: z.string().trim().max(300).optional().or(z.literal("")),
      instagram: z.string().trim().max(300).optional().or(z.literal("")),
      facebook: z.string().trim().max(300).optional().or(z.literal("")),
      x: z.string().trim().max(300).optional().or(z.literal("")),
      whatsapp: z.string().trim().max(300).optional().or(z.literal("")),
      website: z.string().trim().max(500).optional().or(z.literal("")),
    })
    .optional(),
  websiteUrl: optionalSafeWebsiteSchema,
});

const uploadLogoSchema = z.object({
  fileName: z.string().trim().min(1).max(255).default("organization_logo.png"),
  mimeType: z.string().trim().min(1).max(100),
  base64Data: z.string().min(1, "Image payload is required"),
});

const adminCreateSchema = z.object({
  name: z.string().min(3, "Organization name must be at least 3 characters"),
  province: z.string().min(2, "Province is required"),
  city: z.string().optional(),
  accessCode: z.string().min(4).optional(),
});

const createOrganizationSchema = z.object({
  name: z.string().min(3, "Organization name must be at least 3 characters"),
  province: z.string().min(2, "Province is required"),
  city: z.string().optional(),
  country: z.string().optional(),
  presidentName: z.string().optional(),
  promoterName: z.string().optional(),
  contactEmail: z.string().email().optional().or(z.literal("")),
  contactPhone: z.string().optional(),
  websiteUrl: z.string().optional(),
  sanctioningBody: z.string().optional(),
  accessCode: z.string().min(4).optional(),
});

export class OrganizationController {
  static async listApproved(req: Request, res: Response, next: NextFunction) {
    try {
      const orgs = await OrganizationService.listApprovedOrganizations();
      res.json({ success: true, data: orgs });
    } catch (err) {
      next(err);
    }
  }

  static async listFeatured(req: Request, res: Response, next: NextFunction) {
    try {
      const orgs = await OrganizationService.listFeaturedOrganizations();
      res.json({ success: true, data: orgs });
    } catch (err) {
      next(err);
    }
  }

  static async verifyAccess(req: Request, res: Response, next: NextFunction) {
    try {
      const validated = verifyAccessSchema.parse(req.body);
      const result = await OrganizationService.verifyAccessCode(validated.organizationId, validated.accessCode);
      res.json({ success: true, ...result });
    } catch (err) {
      next(err);
    }
  }

  static async onboard(req: Request, res: Response, next: NextFunction) {
    try {
      const organizationId = req.params.id;
      assertNoAdminOnlyOrgFields(req.body);
      const validated = onboardSchema.parse(req.body);
      const updated = await OrganizationService.completeOnboarding(
        organizationId,
        {
          presidentName: validated.presidentName,
          foundationDate: validated.foundationDate,
          province: validated.province,
          city: validated.city,
          abbreviation: validated.abbreviation ?? validated.shortCode,
          bio: validated.bio ?? validated.description,
          contactEmail: validated.contactEmail,
          contactPhone: validated.contactPhone,
          socialHandle: validated.socialHandle,
          socialLinks: validated.socialLinks,
          websiteUrl: validated.websiteUrl,
        },
        req.user!
      );
      res.json({ success: true, organization: updated });
    } catch (err) {
      next(err);
    }
  }

  static async updateProfile(req: Request, res: Response, next: NextFunction) {
    try {
      const organizationId = req.params.id;
      assertNoAdminOnlyOrgFields(req.body);
      const validated = updateProfileSchema.parse(req.body);
      const updated = await OrganizationService.updateOrganizationProfile(
        organizationId,
        {
          presidentName: validated.presidentName,
          foundationDate: validated.foundationDate,
          province: validated.province,
          city: validated.city,
          abbreviation: validated.abbreviation !== undefined ? validated.abbreviation : validated.shortCode,
          bio: validated.bio !== undefined ? validated.bio : validated.description,
          contactEmail: validated.contactEmail,
          contactPhone: validated.contactPhone,
          socialHandle: validated.socialHandle,
          socialLinks: validated.socialLinks,
          websiteUrl: validated.websiteUrl,
        },
        req.user!
      );
      res.json({ success: true, organization: updated, data: updated });
    } catch (err) {
      next(err);
    }
  }

  static async uploadLogo(req: Request, res: Response, next: NextFunction) {
    try {
      const organizationId = req.params.id;
      const validated = uploadLogoSchema.parse(req.body);
      const rawBase64 = validated.base64Data
        .replace(/^data:[^;]+;base64,/i, "")
        .replace(/\s+/g, "");
      if (!rawBase64 || !/^[A-Za-z0-9+/]+={0,2}$/.test(rawBase64)) {
        throw new BadRequestError("Invalid base64 image payload.", {
          code: "INVALID_BASE64_PAYLOAD",
        });
      }
      const buffer = Buffer.from(rawBase64, "base64");
      if (buffer.length === 0) {
        throw new BadRequestError("Uploaded image payload is empty.", {
          code: "EMPTY_UPLOAD_PAYLOAD",
        });
      }

      const updated = await OrganizationService.uploadOrganizationLogo(
        organizationId,
        {
          fileName: validated.fileName,
          mimeType: validated.mimeType,
          buffer,
        },
        req.user!
      );
      res.status(200).json({ success: true, organization: updated, data: updated });
    } catch (err) {
      next(err);
    }
  }

  static async removeLogo(req: Request, res: Response, next: NextFunction) {
    try {
      const organizationId = req.params.id;
      const updated = await OrganizationService.removeOrganizationLogo(organizationId, req.user!);
      res.status(200).json({ success: true, organization: updated, data: updated });
    } catch (err) {
      next(err);
    }
  }

  static async adminCreate(req: Request, res: Response, next: NextFunction) {
    try {
      const validated = adminCreateSchema.parse(req.body);
      const result = await OrganizationService.adminCreateOrganization({
        ...validated,
        adminUserId: req.user?.id,
      });
      res.status(201).json({ success: true, ...result });
    } catch (err) {
      next(err);
    }
  }

  static async create(req: Request, res: Response, next: NextFunction) {
    try {
      const validated = createOrganizationSchema.parse(req.body);
      const result = await OrganizationService.createOrganization({
        ...validated,
        presidentName: validated.presidentName || validated.promoterName,
        contactEmail: validated.contactEmail || undefined,
      });
      res.status(201).json({ success: true, ...result });
    } catch (err) {
      next(err);
    }
  }

  static async getById(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const org = await OrganizationService.getById(id);
      res.json({ success: true, data: org });
    } catch (err) {
      next(err);
    }
  }

  static async listEventsForOrganization(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const eventsList = await TournamentService.listEvents({ organizationId: id });
      res.json({ success: true, data: eventsList });
    } catch (err) {
      next(err);
    }
  }

  static async listChampionsForOrganization(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const champions = await OrganizationService.getChampionsForOrganization(id);
      res.json({ success: true, data: champions });
    } catch (err) {
      next(err);
    }
  }

  static async adminRotateCode(req: Request, res: Response, next: NextFunction) {
    try {
      const organizationId = req.params.id;
      const result = await OrganizationService.adminRotateCode(
        organizationId,
        req.body.newCode,
        req.user?.id
      );
      res.json({ success: true, ...result });
    } catch (err) {
      next(err);
    }
  }
}

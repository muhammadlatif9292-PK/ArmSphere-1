import { Request, Response, NextFunction } from "express";
import { z } from "zod";
import { UnauthorizedError } from "@armsphere/core";
import { uuidString } from "../utils/validators.js";
import { TeamCertificationService } from "../services/teamCertification.js";

const ReviewTeamRequestSchema = z.object({
  decision: z
    .string()
    .transform((v) => v.trim().toUpperCase())
    .refine((v) => ["APPROVE", "APPROVED", "REJECT", "REJECTED"].includes(v), {
      message: "Decision must be APPROVE or REJECT.",
    })
    .transform((v) => (v.startsWith("APPROV") ? "APPROVE" : "REJECT") as "APPROVE" | "REJECT"),
  certificationLevel: z.string().trim().min(2).max(100).optional(),
  reviewNotes: z.string().trim().max(1000).optional(),
  notes: z.string().trim().max(1000).optional(),
});

const GrantTeamCertificationSchema = z
  .object({
    userId: uuidString().optional(),
    athleteId: uuidString().optional(),
    certificationLevel: z.string().trim().min(2).max(100).optional(),
    notes: z.string().trim().max(1000).optional(),
  })
  .refine((d) => Boolean(d.userId || d.athleteId), {
    message: "Either userId or athleteId is required.",
  });

const RevokeTeamCertificationSchema = z.object({
  reason: z.string().trim().min(3, "A concise revocation reason is required.").max(1000),
});

export class TeamCertificationController {
  static async listEligibleTeams(_req: Request, res: Response, next: NextFunction) {
    try {
      const teams = await TeamCertificationService.listEligibleTeams();
      res.status(200).json({ success: true, data: teams });
    } catch (err) {
      next(err);
    }
  }

  static async getEligibility(req: Request, res: Response, next: NextFunction) {
    try {
      const eligibility = await TeamCertificationService.evaluateEligibility(
        req.params.teamId as string
      );
      res.status(200).json({ success: true, data: eligibility });
    } catch (err) {
      next(err);
    }
  }

  static async listRequests(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) throw new UnauthorizedError("Authentication required.");
      const status = typeof req.query.status === "string" ? req.query.status : undefined;
      const requests = await TeamCertificationService.listRequests(
        req.user.id,
        req.user.role,
        req.params.teamId as string,
        status
      );
      res.status(200).json({ success: true, data: requests });
    } catch (err) {
      next(err);
    }
  }

  static async reviewRequest(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) throw new UnauthorizedError("Authentication required.");
      const parsed = ReviewTeamRequestSchema.safeParse(req.body);
      if (!parsed.success) throw parsed.error;
      const result = await TeamCertificationService.reviewRequest(
        req.user.id,
        req.user.role,
        req.params.teamId as string,
        req.params.requestId as string,
        parsed.data
      );
      res.status(200).json({ success: true, data: result });
    } catch (err) {
      next(err);
    }
  }

  static async listCertifications(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) throw new UnauthorizedError("Authentication required.");
      const certs = await TeamCertificationService.listCertifications(
        req.user.id,
        req.user.role,
        req.params.teamId as string
      );
      res.status(200).json({ success: true, data: certs });
    } catch (err) {
      next(err);
    }
  }

  static async grantCertification(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) throw new UnauthorizedError("Authentication required.");
      const parsed = GrantTeamCertificationSchema.safeParse(req.body);
      if (!parsed.success) throw parsed.error;
      const result = await TeamCertificationService.grantCertification(
        req.user.id,
        req.user.role,
        req.params.teamId as string,
        parsed.data
      );
      res.status(201).json({ success: true, data: result });
    } catch (err) {
      next(err);
    }
  }

  static async revokeCertification(req: Request, res: Response, next: NextFunction) {
    try {
      if (!req.user) throw new UnauthorizedError("Authentication required.");
      const parsed = RevokeTeamCertificationSchema.safeParse(req.body);
      if (!parsed.success) throw parsed.error;
      const result = await TeamCertificationService.revokeCertification(
        req.user.id,
        req.user.role,
        req.params.teamId as string,
        req.params.certId as string,
        parsed.data.reason
      );
      res.status(200).json({ success: true, data: result });
    } catch (err) {
      next(err);
    }
  }
}

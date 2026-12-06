import { Request, Response, NextFunction } from "express";
import { z } from "zod";
import {
  TeamChallengeService,
  CreateTeamChallengeInput,
  MirrorMatchAssignmentInput,
  CounterEditChallengeInput,
  ApproveCounterInput,
  FriendlyScorecardInput,
} from "../services/teamChallenge.js";
import { MatchService, MatchIntegrityError } from "../services/match.js";
import { db } from "../config/db.js";
import { teamChallenges, teamChallengeBouts } from "@armsphere/db-schema";
import { eq, and } from "drizzle-orm";
import { BadRequestError, NotFoundError } from "@armsphere/core";

const createChallengeBoutSchema = z.object({
  boutOrder: z.number().int().positive().optional(),
  arm: z.enum(["RIGHT", "LEFT", "right", "left"]),
  challengerAthleteId: z.string().uuid("Invalid challenger athlete ID"),
  weightCategory: z.string().max(60).nullable().optional(),
});

const createChallengeSchema = z.object({
  challengerTeamId: z.string().uuid("Invalid challenger team ID"),
  opponentTeamId: z.string().uuid("Invalid opponent team ID"),
  mode: z.enum(["FRIENDLY", "OFFICIAL_RATED", "friendly", "official_rated"]).optional(),
  bouts: z
    .array(createChallengeBoutSchema)
    .min(1, "At least 1 nominated bout is required"),
  refereeUserId: z.string().uuid("Invalid referee user ID").nullable().optional(),
  proposedScheduledAt: z.string().nullable().optional(),
  proposedVenue: z.string().max(255).nullable().optional(),
  proposedCity: z.string().max(120).nullable().optional(),
  notes: z.string().max(2000).nullable().optional(),
});

const mirrorMatchSchema = z.object({
  assignments: z
    .array(
      z.object({
        boutId: z.string().uuid("Invalid bout ID"),
        opponentAthleteId: z.string().uuid("Invalid opponent athlete ID"),
      })
    )
    .min(1, "At least 1 bout assignment is required"),
  acceptProposedSchedule: z.boolean().optional(),
});

const counterEditSchema = z.object({
  dropBoutIds: z.array(z.string().uuid()).optional(),
  updates: z
    .array(
      z.object({
        boutId: z.string().uuid(),
        arm: z.enum(["RIGHT", "LEFT", "right", "left"]).optional(),
        weightCategory: z.string().max(60).optional(),
        challengerAthleteId: z.string().uuid().optional(),
        opponentAthleteId: z.string().uuid().nullable().optional(),
      })
    )
    .optional(),
  addBouts: z
    .array(
      z.object({
        arm: z.enum(["RIGHT", "LEFT", "right", "left"]),
        weightCategory: z.string().max(60).optional(),
        challengerAthleteId: z.string().uuid(),
        opponentAthleteId: z.string().uuid().nullable().optional(),
      })
    )
    .optional(),
  notes: z.string().max(2000).nullable().optional(),
});

const approveCounterSchema = z.object({
  assignments: z
    .array(
      z.object({
        boutId: z.string().uuid(),
        challengerAthleteId: z.string().uuid().optional(),
        opponentAthleteId: z.string().uuid().optional(),
      })
    )
    .optional(),
});

const updateReadinessSchema = z.object({
  readiness: z.enum(["READY", "UNAVAILABLE", "ready", "unavailable"]),
});

const inviteRefereeSchema = z.object({
  refereeUserId: z.string().uuid("Invalid referee user ID"),
});

const respondRefereeSchema = z.object({
  action: z
    .enum(["ACCEPT", "DECLINE", "ACCEPTED", "DECLINED", "accept", "decline", "accepted", "declined"])
    .optional(),
  response: z
    .enum(["ACCEPT", "DECLINE", "ACCEPTED", "DECLINED", "accept", "decline", "accepted", "declined"])
    .optional(),
});

const proposeScheduleSchema = z.object({
  scheduledAt: z.string().optional(),
  proposedScheduledAt: z.string().optional(),
  venue: z.string().max(255).optional(),
  proposedVenue: z.string().max(255).optional(),
  city: z.string().max(120).nullable().optional(),
  proposedCity: z.string().max(120).nullable().optional(),
});

const captainChatSchema = z.object({
  targetCaptainUserId: z.string().uuid().optional(),
});

const friendlyScorecardSchema = z.object({
  results: z
    .array(
      z.object({
        boutId: z.string().uuid("Invalid bout ID"),
        winnerSide: z
          .enum(["CHALLENGER", "OPPONENT", "challenger", "opponent"])
          .optional(),
        winnerAthleteId: z.string().uuid().optional(),
        scoreChallenger: z.number().int().nonnegative().optional(),
        scoreOpponent: z.number().int().nonnegative().optional(),
      })
    )
    .min(1, "At least 1 bout result is required"),
});

const verifyQrSchema = z.object({
  qrPayload: z.string().optional(),
  qrCode: z.string().optional(),
  profileQrCode: z.string().optional(),
  boutId: z.string().uuid().optional(),
});

const submitOfficialBoutResultSchema = z.object({
  winnerId: z.string().uuid().optional(),
  winnerAthleteId: z.string().uuid().optional(),
  winnerSide: z
    .enum(["CHALLENGER", "OPPONENT", "challenger", "opponent"])
    .optional(),
  scoreLine: z.string().optional(),
  scoreChallenger: z.number().int().nonnegative().optional(),
  scoreOpponent: z.number().int().nonnegative().optional(),
  submissionMode: z
    .enum(["NORMAL", "OVERRIDE", "normal", "override"])
    .optional(),
  overrideReason: z.string().nullable().optional(),
  targetMatchId: z.string().uuid().nullable().optional(),
  idempotencyKey: z.string().optional(),
});

export class TeamChallengeController {
  /**
   * POST /api/team-challenges
   */
  static async createChallenge(req: Request, res: Response, next: NextFunction) {
    try {
      const validated = createChallengeSchema.parse(req.body);
      const userId = req.user!.id;

      const challenge = await TeamChallengeService.createChallenge(
        userId,
        validated as CreateTeamChallengeInput
      );

      res.status(201).json({
        success: true,
        data: challenge,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * GET /api/team-challenges
   */
  static async listChallenges(req: Request, res: Response, next: NextFunction) {
    try {
      const userId = req.user!.id;
      const teamId =
        typeof req.query.teamId === "string" ? req.query.teamId : undefined;
      const status =
        typeof req.query.status === "string" ? req.query.status : undefined;

      const list = await TeamChallengeService.listMyChallenges(userId, {
        teamId,
        status,
      });

      res.status(200).json({
        success: true,
        data: list,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * GET /api/team-challenges/team/:teamId
   */
  static async listTeamChallenges(req: Request, res: Response, next: NextFunction) {
    try {
      const { teamId } = req.params;
      const status =
        typeof req.query.status === "string" ? req.query.status : undefined;
      const list = await TeamChallengeService.listTeamChallenges(
        teamId,
        req.user?.id,
        status
      );

      res.status(200).json({
        success: true,
        data: list,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * GET /api/team-challenges/:id
   */
  static async getChallenge(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const challenge = await TeamChallengeService.getChallengeById(
        id,
        req.user?.id
      );

      res.status(200).json({
        success: true,
        data: challenge,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /api/team-challenges/:id/mirror-match
   */
  static async mirrorMatch(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const validated = mirrorMatchSchema.parse(req.body);
      const updated = await TeamChallengeService.mirrorMatchLineup(
        id,
        req.user!.id,
        validated as MirrorMatchAssignmentInput
      );

      res.status(200).json({
        success: true,
        data: updated,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /api/team-challenges/:id/counter-edit
   */
  static async counterEdit(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const validated = counterEditSchema.parse(req.body);
      const updated = await TeamChallengeService.counterEditLineup(
        id,
        req.user!.id,
        validated as CounterEditChallengeInput
      );

      res.status(200).json({
        success: true,
        data: updated,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /api/team-challenges/:id/approve-counter
   */
  static async approveCounter(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const validated = approveCounterSchema.parse(req.body || {});
      const updated = await TeamChallengeService.approveCounterProposal(
        id,
        req.user!.id,
        validated as ApproveCounterInput
      );

      res.status(200).json({
        success: true,
        data: updated,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * PATCH /api/team-challenges/:id/bouts/:boutId/readiness
   */
  static async updateBoutReadiness(
    req: Request,
    res: Response,
    next: NextFunction
  ) {
    try {
      const { id, boutId } = req.params;
      const validated = updateReadinessSchema.parse(req.body);
      const readiness =
        validated.readiness.toUpperCase() === "UNAVAILABLE"
          ? "UNAVAILABLE"
          : "READY";

      const updated = await TeamChallengeService.updateBoutReadiness(
        id,
        boutId,
        req.user!.id,
        readiness
      );

      res.status(200).json({
        success: true,
        data: updated,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * GET /api/team-challenges/referees/certified & GET /api/referees/certified
   */
  static async listCertifiedReferees(
    req: Request,
    res: Response,
    next: NextFunction
  ) {
    try {
      const q =
        typeof req.query.q === "string"
          ? req.query.q
          : typeof req.query.search === "string"
          ? req.query.search
          : undefined;
      const challengeId =
        typeof req.query.challengeId === "string"
          ? req.query.challengeId
          : undefined;
      const rawExclude =
        typeof req.query.excludeTeamIds === "string"
          ? req.query.excludeTeamIds
          : "";
      const excludeTeamIds = rawExclude
        .split(",")
        .map((s) => s.trim())
        .filter(Boolean);

      if (typeof req.query.challengerTeamId === "string") {
        excludeTeamIds.push(req.query.challengerTeamId);
      }
      if (typeof req.query.opponentTeamId === "string") {
        excludeTeamIds.push(req.query.opponentTeamId);
      }

      const referees = await TeamChallengeService.listCertifiedReferees({
        q,
        challengeId,
        excludeTeamIds,
      });

      res.status(200).json({
        success: true,
        data: referees,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /api/team-challenges/:id/referee/invite
   */
  static async inviteReferee(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const validated = inviteRefereeSchema.parse(req.body);
      const updated = await TeamChallengeService.inviteReferee(
        id,
        req.user!.id,
        validated.refereeUserId
      );

      res.status(200).json({
        success: true,
        data: updated,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /api/team-challenges/:id/referee/respond
   */
  static async respondReferee(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const validated = respondRefereeSchema.parse(req.body);
      const actionRaw = validated.action || validated.response;
      if (!actionRaw) {
        throw new BadRequestError(
          "Action ('ACCEPT' or 'DECLINE') is required."
        );
      }

      const updated = await TeamChallengeService.respondToRefereeInvite(
        id,
        req.user!.id,
        actionRaw.toUpperCase() as any
      );

      res.status(200).json({
        success: true,
        data: updated,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * GET /api/team-challenges/referee/assignments & GET /api/referee/assignments
   */
  static async listRefereeAssignments(
    req: Request,
    res: Response,
    next: NextFunction
  ) {
    try {
      const assignments =
        await TeamChallengeService.listRefereeClubWarAssignments(req.user!.id);

      res.status(200).json({
        success: true,
        data: assignments,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /api/team-challenges/:id/schedule/propose
   */
  static async proposeSchedule(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const validated = proposeScheduleSchema.parse(req.body);
      const updated = await TeamChallengeService.proposeSchedule(
        id,
        req.user!.id,
        validated
      );

      res.status(200).json({
        success: true,
        data: updated,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /api/team-challenges/:id/schedule/confirm
   */
  static async confirmSchedule(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const updated = await TeamChallengeService.confirmSchedule(
        id,
        req.user!.id
      );

      res.status(200).json({
        success: true,
        data: updated,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /api/team-challenges/:id/captain-chat
   */
  static async openCaptainChat(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const validated = captainChatSchema.parse(req.body || {});
      const chatData = await TeamChallengeService.openCaptainChat(
        id,
        req.user!.id,
        validated.targetCaptainUserId
      );

      res.status(200).json({
        success: true,
        data: chatData,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /api/team-challenges/:id/friendly-scorecard
   */
  static async submitFriendlyScorecard(
    req: Request,
    res: Response,
    next: NextFunction
  ) {
    try {
      const { id } = req.params;
      const validated = friendlyScorecardSchema.parse(req.body);
      const updated = await TeamChallengeService.submitFriendlyScorecard(
        id,
        req.user!.id,
        validated as FriendlyScorecardInput
      );

      res.status(200).json({
        success: true,
        data: updated,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /api/team-challenges/:id/friendly-scorecard/confirm
   */
  static async confirmFriendlyScorecard(
    req: Request,
    res: Response,
    next: NextFunction
  ) {
    try {
      const { id } = req.params;
      const updated = await TeamChallengeService.confirmFriendlyScorecard(
        id,
        req.user!.id
      );

      res.status(200).json({
        success: true,
        data: updated,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /api/team-challenges/:id/decline
   */
  static async declineChallenge(
    req: Request,
    res: Response,
    next: NextFunction
  ) {
    try {
      const { id } = req.params;
      const updated = await TeamChallengeService.declineChallenge(
        id,
        req.user!.id
      );

      res.status(200).json({
        success: true,
        data: updated,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /api/team-challenges/:id/cancel
   */
  static async cancelChallenge(
    req: Request,
    res: Response,
    next: NextFunction
  ) {
    try {
      const { id } = req.params;
      const updated = await TeamChallengeService.cancelChallenge(
        id,
        req.user!.id
      );

      res.status(200).json({
        success: true,
        data: updated,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /api/team-challenges/:id/bouts/:boutId/verify-qr
   */
  static async verifyBoutParticipantQr(
    req: Request,
    res: Response,
    next: NextFunction
  ) {
    try {
      const { id } = req.params;
      const validated = verifyQrSchema.parse(req.body);
      const boutId = req.params.boutId || validated.boutId;
      if (!boutId) {
        throw new BadRequestError("boutId is required for QR verification.");
      }

      const qrPayload =
        validated.qrPayload || validated.qrCode || validated.profileQrCode || "";

      const verificationResult =
        await TeamChallengeService.verifyBoutParticipantQr(
          id,
          boutId,
          req.user!.id,
          qrPayload
        );

      res.status(200).json({
        success: true,
        data: verificationResult,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * POST /api/team-challenges/:id/bouts/:boutId/result
   * Bridges Official Rated Club War bout submission directly into MatchService.createMatch
   * (with full Block 2 Match Integrity, duplicate lock, and 48-hour audited override support).
   */
  static async submitOfficialBoutResult(
    req: Request,
    res: Response,
    next: NextFunction
  ) {
    try {
      const { id, boutId } = req.params;
      const validated = submitOfficialBoutResultSchema.parse(req.body);

      const [bout] = await db
        .select()
        .from(teamChallengeBouts)
        .where(
          and(
            eq(teamChallengeBouts.id, boutId),
            eq(teamChallengeBouts.challengeId, id)
          )
        )
        .limit(1);

      if (!bout) {
        throw new NotFoundError("Club War bout not found.");
      }

      if (!bout.challengerAthleteId || !bout.opponentAthleteId) {
        throw new BadRequestError(
          "Both challenger and opponent pullers must be assigned before certifying a bout result."
        );
      }

      let winnerId = validated.winnerId || validated.winnerAthleteId;
      if (!winnerId && validated.winnerSide) {
        winnerId =
          validated.winnerSide.toUpperCase() === "OPPONENT"
            ? bout.opponentAthleteId
            : bout.challengerAthleteId;
      }
      if (winnerId) {
        const resolved = await TeamChallengeService.resolveAthleteProfile(
          winnerId
        );
        if (resolved) winnerId = resolved.id;
      }

      if (!winnerId) {
        throw new BadRequestError(
          "winnerId (or winnerSide) is required to certify an official bout result."
        );
      }

      const scoreLine =
        validated.scoreLine ||
        `${validated.scoreChallenger ?? (winnerId === bout.challengerAthleteId ? 3 : 0)}-${
          validated.scoreOpponent ?? (winnerId === bout.opponentAthleteId ? 3 : 0)
        }`;

      const match = await MatchService.createMatch(
        req.user!.id,
        {
          challengerId: bout.challengerAthleteId,
          opponentId: bout.opponentAthleteId,
          arm: (bout.arm as "RIGHT" | "LEFT") || "RIGHT",
          winnerId,
          scoreLine,
          matchContext: "TEAM_CHALLENGE",
          teamChallengeBoutId: bout.id,
          divisionKey: bout.weightCategory || "Open",
          roundNumber: bout.boutOrder,
          submissionMode: validated.submissionMode,
          overrideReason: validated.overrideReason,
          targetMatchId: validated.targetMatchId ?? bout.matchId ?? null,
          idempotencyKey: validated.idempotencyKey,
        },
        (req.headers["x-idempotency-key"] as string | undefined) ||
          validated.idempotencyKey
      );

      const hydratedChallenge = await TeamChallengeService.getChallengeById(
        id,
        req.user!.id
      );

      res.status(200).json({
        success: true,
        matchId: match.id,
        match,
        data: hydratedChallenge,
      });
    } catch (error: any) {
      if (
        error instanceof MatchIntegrityError ||
        error?.name === "MatchIntegrityError"
      ) {
        const statusCode = error.statusCode || 409;
        return res.status(statusCode).json({
          success: false,
          type: "about:blank",
          title: statusCode === 429 ? "Too Many Requests" : "Conflict",
          status: statusCode,
          detail: error.payload?.message || error.message,
          ...error.payload,
        });
      }
      next(error);
    }
  }
}

import { Request, Response, NextFunction } from "express";
import { MatchService, CreateMatchInput, MatchIntegrityError } from "../services/match.js";
import { PeerMatchService } from "../services/peerMatch.js";
import { z } from "zod";
import { uuidString } from '../utils/validators.js';
import { BadRequestError, ForbiddenError } from "@armsphere/core";

// Validation Schemas
const submitMatchSchema = z.object({
  challengerId: uuidString("Challenger ID must be a valid UUID"),
  opponentId: uuidString("Opponent ID must be a valid UUID"),
  arm: z.enum(["LEFT", "RIGHT", "left", "right"]),
  winnerId: uuidString("Winner ID must be a valid UUID"),
  scoreLine: z.string().min(3, "Score line must be at least 3 characters"),
  scorePerspective: z.enum(["CORNER_ORDERED", "WINNER_PERSPECTIVE"]).optional(),
  evidenceUrl: z.string().url("Evidence URL must be a valid URL").optional(),
  province: z.string().min(1).optional(),
  idempotencyKey: z.string().min(1).optional(),
  matchContext: z.enum(["STANDALONE", "TOURNAMENT", "TEAM_CHALLENGE", "standalone", "tournament", "team_challenge"]).optional(),
  tournamentId: uuidString().nullable().optional(),
  divisionKey: z.string().nullable().optional(),
  roundNumber: z.number().int().nullable().optional(),
  tournamentBoutId: z.string().nullable().optional(),
  teamChallengeBoutId: z.string().nullable().optional(),
  submissionMode: z.enum(["NORMAL", "OVERRIDE", "NEXT_ROUND", "normal", "override", "next_round"]).optional(),
  targetMatchId: uuidString().nullable().optional(),
  overrideReason: z.string().nullable().optional(),
});

const disputeMatchSchema = z.object({
  reason: z.string().min(5, "Reason for dispute must be at least 5 characters"),
});

const voidMatchSchema = z.object({
  reason: z.string().min(5, "Reason for voiding must be at least 5 characters"),
});

const getRecentMatchesQuerySchema = z.object({
  limit: z.preprocess((val) => (val ? parseInt(val as string, 10) : 20), z.number().min(1).max(100)).default(20),
  offset: z.preprocess((val) => (val ? parseInt(val as string, 10) : 0), z.number().min(0)).default(0),
});

const matchIdParamSchema = uuidString("Invalid match ID");

const peerEligibilityQuerySchema = z.object({
  opponentId: z.string().min(1, "Opponent ID or QR code is required"),
  arm: z.enum(["LEFT", "RIGHT", "left", "right"]).default("RIGHT"),
});

const proposePeerMatchSchema = z.object({
  opponentId: z.string().min(1, "Opponent ID or QR code is required"),
  arm: z.enum(["LEFT", "RIGHT", "left", "right"]),
  winnerId: z.string().min(1).optional(),
  winnerSide: z.enum(["CHALLENGER", "OPPONENT", "ME", "YOU", "RED", "BLUE", "challenger", "opponent"]).optional(),
  scoreLine: z.string().min(3, "Score line must be at least 3 characters"),
  scorePerspective: z.enum(["CORNER_ORDERED", "WINNER_PERSPECTIVE"]).optional(),
  formatRounds: z.number().int().min(1).max(99).nullable().optional(),
  note: z.string().max(300).nullable().optional(),
  idempotencyKey: z.string().min(1).max(200).nullable().optional(),
});

const counterPeerMatchSchema = z.object({
  arm: z.enum(["LEFT", "RIGHT", "left", "right"]).optional(),
  winnerId: z.string().min(1).optional(),
  winnerSide: z.enum(["CHALLENGER", "OPPONENT", "RED", "BLUE", "challenger", "opponent"]).optional(),
  scoreLine: z.string().min(3, "Score line must be at least 3 characters"),
  scorePerspective: z.enum(["CORNER_ORDERED", "WINNER_PERSPECTIVE"]).optional(),
  formatRounds: z.number().int().min(1).max(99).nullable().optional(),
  note: z.string().max(300).nullable().optional(),
});

export class MatchController {
  /**
   * Post a new competitive match outcome (submitted by an authorized official: referee, provincial/national director, or system admin — not by match participants themselves)
   */
  static async submitMatch(req: Request, res: Response, next: NextFunction) {
    try {
      const validated = submitMatchSchema.parse(req.body) as CreateMatchInput;
      const refereeId = req.user!.id;
      const idempotencyKey =
        (req.headers["x-idempotency-key"] as string | undefined) ||
        validated.idempotencyKey;

      const match = await MatchService.createMatch(refereeId, validated, idempotencyKey);

      res.status(202).json({
        success: true,
        matchId: match.id,
        status: match.status,
        data: match,
      });
    } catch (error: any) {
      if (error instanceof MatchIntegrityError || error?.name === "MatchIntegrityError") {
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

  /**
   * Retrieve details of a specific match by ID
   */
  static async getMatch(req: Request, res: Response, next: NextFunction) {
    try {
      const matchId = matchIdParamSchema.parse(req.params.id);
      const match = await MatchService.getMatchById(matchId);

      res.status(200).json({
        success: true,
        data: match,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * Verify and close a pending match, updating athlete ELO scores
   */
  static async verifyMatch(req: Request, res: Response, next: NextFunction) {
    try {
      const matchId = matchIdParamSchema.parse(req.params.id);
      const reviewerId = req.user!.id;

      const result = await MatchService.verifyMatch(matchId, reviewerId);

      res.status(200).json({
        success: true,
        data: result,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * Initiate federation dispute for a match
   */
  static async disputeMatch(req: Request, res: Response, next: NextFunction) {
    try {
      const matchId = matchIdParamSchema.parse(req.params.id);
      const validated = disputeMatchSchema.parse(req.body);
      const actorId = req.user!.id;

      const updated = await MatchService.disputeMatch(matchId, actorId, validated.reason);

      res.status(200).json({
        success: true,
        data: updated,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * Admin-only voiding operation that reverses rating adjustments
   */
  static async voidMatch(req: Request, res: Response, next: NextFunction) {
    try {
      const matchId = matchIdParamSchema.parse(req.params.id);
      const validated = voidMatchSchema.parse(req.body);
      const actorId = req.user!.id;

      const updated = await MatchService.voidMatch(matchId, actorId, validated.reason);

      res.status(200).json({
        success: true,
        data: updated,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * Retrieve paginated recent completed matches
   */
  static async getRecentMatches(req: Request, res: Response, next: NextFunction) {
    try {
      const { limit, offset } = getRecentMatchesQuerySchema.parse(req.query);
      const matchesList = await MatchService.getRecentMatches({ limit, offset });

      res.status(200).json({
        success: true,
        data: matchesList,
      });
    } catch (error) {
      next(error);
    }
  }

  /**
   * Check peer-match cooldown/cap eligibility for a pair + arm before submission.
   */
  static async checkPeerEligibility(req: Request, res: Response, next: NextFunction) {
    try {
      const validated = peerEligibilityQuerySchema.parse(req.query);
      const result = await PeerMatchService.checkEligibility({
        actorUserId: req.user!.id,
        opponentIdentifier: validated.opponentId,
        arm: validated.arm,
      });
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  /**
   * List pending / counter-proposed peer matches for the current athlete.
   */
  static async getPendingPeerMatches(req: Request, res: Response, next: NextFunction) {
    try {
      const data = await PeerMatchService.listPendingForUser(req.user!.id);
      res.status(200).json({ success: true, data });
    } catch (error) {
      next(error);
    }
  }

  /**
   * Propose an independent 1v1 peer-confirmed match (ZERO ELO change until confirmed).
   */
  static async proposePeerMatch(req: Request, res: Response, next: NextFunction) {
    try {
      const validated = proposePeerMatchSchema.parse(req.body);
      const idempotencyKey =
        (req.headers["x-idempotency-key"] as string | undefined) ||
        validated.idempotencyKey ||
        null;
      const result = await PeerMatchService.proposePeerMatch(req.user!.id, {
        ...validated,
        idempotencyKey,
      });
      res.status(201).json({ success: true, data: result });
    } catch (error: any) {
      if (error instanceof MatchIntegrityError || error?.name === "MatchIntegrityError") {
        const statusCode = error.statusCode || 409;
        return res.status(statusCode).json({
          success: false,
          status: statusCode,
          detail: error.payload?.message || error.message,
          ...error.payload,
        });
      }
      next(error);
    }
  }

  /**
   * Confirm a pending peer match (updates Overall ELO only; Official ELO untouched).
   */
  static async confirmPeerMatch(req: Request, res: Response, next: NextFunction) {
    try {
      const matchId = matchIdParamSchema.parse(req.params.id);
      const result = await PeerMatchService.confirmPeerMatch(matchId, req.user!.id);
      res.status(200).json({ success: true, data: result });
    } catch (error: any) {
      if (error instanceof MatchIntegrityError || error?.name === "MatchIntegrityError") {
        const statusCode = error.statusCode || 409;
        return res.status(statusCode).json({
          success: false,
          status: statusCode,
          detail: error.payload?.message || error.message,
          ...error.payload,
        });
      }
      next(error);
    }
  }

  /**
   * Counter-propose a corrected score/winner/arm on a pending peer match (capped at 3 rounds).
   */
  static async counterPeerMatch(req: Request, res: Response, next: NextFunction) {
    try {
      const matchId = matchIdParamSchema.parse(req.params.id);
      const validated = counterPeerMatchSchema.parse(req.body);
      const result = await PeerMatchService.counterPeerMatch(matchId, req.user!.id, validated);
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  /**
   * Decline or cancel a pending peer match proposal (zero ELO change).
   */
  static async declinePeerMatch(req: Request, res: Response, next: NextFunction) {
    try {
      const matchId = matchIdParamSchema.parse(req.params.id);
      const result = await PeerMatchService.declinePeerMatch(matchId, req.user!.id);
      res.status(200).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }
}


import { Request, Response, NextFunction } from "express";
import { TournamentService } from "../services/tournament.js";
import { FederationCertificateService } from "../services/federationCertificate.js";
import { z } from "zod";
import { BadRequestError, ForbiddenError, NotFoundError } from "@armsphere/core";
import { UserRole } from "@armsphere/types";
import { TournamentPaymentService, type TournamentPaymentMethod } from "../services/tournamentPayment.js";

const createEventSchema = z.object({
  name: z.string().min(3, "Event name must be at least 3 characters"),
  startDate: z.string().transform((val) => new Date(val)),
  endDate: z.string().transform((val) => new Date(val)),
  registrationStart: z.string().transform((val) => new Date(val)),
  registrationEnd: z.string().transform((val) => new Date(val)),
  province: z.string().min(2, "Province is required"),
  city: z.string().min(2, "City is required"),
  venue: z.string().min(3, "Venue is required"),
  capacity: z.number().int().positive("Capacity must be positive"),
  registrationFeeCents: z.number().int().nonnegative().optional(),
  paymentMethod: z.enum(["STRIPE", "MANUAL_QR"]).optional(),
  paymentQrImageUrl: z.string().nullable().optional(),
  organizerId: z.string().uuid().optional(),
  organizationId: z.string().uuid().optional(),
  status: z.enum(["DRAFT", "PUBLISHED", "REGISTRATION_OPEN", "ONGOING", "COMPLETED"]).optional(),
  step1Config: z.record(z.any()).optional(),
  weightCategories: z.array(z.any()).optional(),
  formatCategory: z.string().optional(),
  eliminationSubFormat: z.string().optional(),
  entryFeePkr: z.number().nonnegative().optional(),
  awardsConfig: z.record(z.any()).optional(),
  spectatorGateConfig: z.record(z.any()).optional(),
  tableCount: z.number().int().optional(),
  tableAssignmentMode: z.string().optional(),
  tables: z.array(z.any()).optional(),
  assignedRefereeIds: z.array(z.string()).optional(),
  assignedReferees: z.array(z.any()).optional(),
  appliedAthletes: z.array(z.any()).optional(),
  scheduleMilestones: z.record(z.any()).optional(),
  registrationOpensAt: z.string().optional(),
  registrationClosesAt: z.string().optional(),
  weighInDate: z.string().optional(),
  weighInStartTime: z.string().optional(),
  weighInEndTime: z.string().optional(),
  competitionStartAt: z.string().optional(),
  finalsAwardsAt: z.string().optional(),
  idempotencyKey: z.string().optional(),
  latitude: z.number().min(-90).max(90).nullable().optional(),
  longitude: z.number().min(-180).max(180).nullable().optional(),
});

const editEventSchema = z.object({
  name: z.string().min(3).optional(),
  startDate: z.string().transform((val) => new Date(val)).optional(),
  endDate: z.string().transform((val) => new Date(val)).optional(),
  registrationStart: z.string().transform((val) => new Date(val)).optional(),
  registrationEnd: z.string().transform((val) => new Date(val)).optional(),
  province: z.string().min(2).optional(),
  city: z.string().min(2).optional(),
  venue: z.string().min(3).optional(),
  capacity: z.number().int().positive().optional(),
  registrationFeeCents: z.number().int().nonnegative().optional(),
  paymentMethod: z.enum(["STRIPE", "MANUAL_QR"]).optional(),
  paymentQrImageUrl: z.string().nullable().optional(),
  organizerId: z.string().uuid().optional(),
  organizationId: z.string().uuid().optional(),
  status: z.enum(["DRAFT", "PUBLISHED", "REGISTRATION_OPEN", "ONGOING", "COMPLETED"]).optional(),
  step1Config: z.record(z.any()).optional(),
  weightCategories: z.array(z.any()).optional(),
  formatCategory: z.string().optional(),
  eliminationSubFormat: z.string().optional(),
  entryFeePkr: z.number().nonnegative().optional(),
  awardsConfig: z.record(z.any()).optional(),
  spectatorGateConfig: z.record(z.any()).optional(),
  tableCount: z.number().int().optional(),
  tableAssignmentMode: z.string().optional(),
  tables: z.array(z.any()).optional(),
  assignedRefereeIds: z.array(z.string()).optional(),
  assignedReferees: z.array(z.any()).optional(),
  appliedAthletes: z.array(z.any()).optional(),
  scheduleMilestones: z.record(z.any()).optional(),
  registrationOpensAt: z.string().optional(),
  registrationClosesAt: z.string().optional(),
  weighInDate: z.string().optional(),
  weighInStartTime: z.string().optional(),
  weighInEndTime: z.string().optional(),
  competitionStartAt: z.string().optional(),
  finalsAwardsAt: z.string().optional(),
  idempotencyKey: z.string().optional(),
  latitude: z.number().min(-90).max(90).nullable().optional(),
  longitude: z.number().min(-180).max(180).nullable().optional(),
});

const registerAthleteSchema = z.object({
  eventId: z.string().uuid("Event ID must be a valid UUID"),
  athleteId: z.string().uuid("Athlete ID must be a valid UUID"),
  division: z.string().min(2, "Division is required"),
  divisionId: z.string().optional(),
  weightClass: z.string().min(2, "Weight class is required"),
  arm: z.enum(["LEFT", "RIGHT", "BOTH"]),
  notes: z.string().optional(),
  allowUpdate: z.boolean().optional(),
});

const paymentConfigSchema = z.object({
  raastId: z.string().max(128).optional(),
  easypaisaNumber: z.string().max(32).optional(),
  jazzcashNumber: z.string().max(32).optional(),
  bankName: z.string().max(128).optional(),
  bankIban: z.string().max(64).optional(),
  accountTitle: z.string().max(128).optional(),
  instructions: z.string().max(1000).optional(),
  cashAtVenueEnabled: z.boolean().optional(),
}).strict();

const submitTournamentPaymentSchema = z.object({
  registrationId: z.string().uuid(),
  method: z.enum(["RAAST", "EASYPAISA", "JAZZCASH", "BANK_IBFT", "CASH_AT_VENUE"]),
  transactionReference: z.string().max(128).optional(),
  receiptMimeType: z.enum(["image/jpeg", "image/jpg", "image/png"]).optional(),
  receiptImageBase64: z.string().max(7_000_000).optional(),
}).strict();

const reviewTournamentPaymentSchema = z.object({
  decision: z.enum(["APPROVE", "REJECT"]),
  reason: z.string().max(1000).optional(),
}).strict();

const updateMyEventRegistrationSchema = z.object({
  athleteId: z.string().uuid().optional(),
  division: z.string().min(2, "Division is required"),
  divisionId: z.string().optional(),
  weightClass: z.string().min(2, "Weight class is required"),
  arm: z.enum(["LEFT", "RIGHT", "BOTH"]),
  notes: z.string().optional(),
});

const recordWeighInSchema = z.object({
  registrationId: z.string().uuid("Registration ID must be a valid UUID"),
  weight: z.number().positive("Weight must be positive")
});

const verifyProfileQrSchema = z.object({
  profileQrCode: z.string().min(1).optional(),
  qrPayload: z.string().min(1).optional(),
  qrCode: z.string().min(1).optional(),
  accompanyingGuests: z.number().int().min(0).max(20).optional(),
  matchId: z.string().uuid().optional(),
});

const reassignSchema = z.object({
  registrationId: z.string().uuid("Registration ID must be valid"),
  newDivision: z.string().min(2, "New division must be at least 2 characters").optional(),
  newWeightClass: z.string().min(2, "New weight class is required"),
  newArm: z.enum(["LEFT", "RIGHT", "BOTH"]).optional(),
});

const createBracketSchema = z.object({
  eventId: z.string().uuid(),
  name: z.string().min(3),
  format: z.enum(["SINGLE_ELIMINATION", "DOUBLE_ELIMINATION", "ROUND_ROBIN", "SUPERMATCH", "GROUP_KNOCKOUT"]),
  division: z.string().min(2),
  weightClass: z.string().min(2),
  arm: z.enum(["LEFT", "RIGHT"])
});

const overrideSeedSchema = z.object({
  bracketId: z.string().uuid(),
  athleteId: z.string().uuid(),
  newPosition: z.number().int().positive()
});

const createTableSchema = z.object({
  eventId: z.string().uuid("Event ID must be a valid UUID").optional(),
  name: z.string().min(2, "Table name must be at least 2 characters")
});

const assignRefereeSchema = z.object({
  matchId: z.string().uuid("Match ID must be a valid UUID"),
  refereeId: z.string().uuid("Referee ID must be a valid UUID")
});

const callMatchSchema = z.object({
  matchId: z.string().uuid("Match ID must be a valid UUID"),
  tableId: z.string().uuid("Table ID must be a valid UUID")
});

const unassignMatchSchema = z.object({
  matchId: z.string().uuid("Match ID must be a valid UUID")
});

const queueMatchSchema = z.object({
  tableId: z.string().uuid("Table ID must be a valid UUID"),
  matchId: z.string().uuid("Match ID must be a valid UUID"),
  position: z.number().int().positive("Queue position must be a positive integer").optional()
});

const rebalanceQueueSchema = z.object({
  matchId: z.string().uuid("Match ID must be a valid UUID"),
  targetTableId: z.string().uuid("Target table ID must be a valid UUID"),
  targetPosition: z.number().int().positive("Target queue position must be a positive integer").optional()
});

const submitResultSchema = z.object({
  matchId: z.string(),
  winnerId: z.string(),
  scoreLine: z.string().min(3),
  submissionMode: z.enum(["NORMAL", "OVERRIDE", "NEXT_ROUND"]).optional(),
  overrideReason: z.string().optional(),
  targetMatchId: z.string().optional(),
  idempotencyKey: z.string().optional(),
});

// Route IDs are PostgreSQL uuid columns; validate the shape before any query so a
// malformed identifier returns a clean 400 instead of a database 500.
const eventIdParamSchema = z.string().uuid("Invalid event ID");

export class TournamentController {
  // Event Management
  static async listEvents(req: Request, res: Response, next: NextFunction) {
    try {
      const { status, timeframe, organizerId, organizationId } = req.query;
      const parsedTimeframe = timeframe === "upcoming" || timeframe === "past" ? timeframe : undefined;
      const eventsList = await TournamentService.listEvents(
        {
          status: status?.toString(),
          timeframe: parsedTimeframe,
          organizerId: organizerId?.toString(),
          organizationId: organizationId?.toString(),
        },
        req.user?.id
      );
      res.json(eventsList);
    } catch (error) {
      next(error);
    }
  }

  static async getEvent(req: Request, res: Response, next: NextFunction) {
    try {
      const id = eventIdParamSchema.parse(req.params.id);
      const event = await TournamentService.getEvent(id, req.user?.id);
      res.json(event);
    } catch (error) {
      next(error);
    }
  }

  static async getMyEventRegistration(req: Request, res: Response, next: NextFunction) {
    try {
      const id = eventIdParamSchema.parse(req.params.id);
      const result = await TournamentService.getMyEventRegistration(id, req.user!.id);
      res.json(result);
    } catch (error) {
      next(error);
    }
  }

  static async updateMyEventRegistration(req: Request, res: Response, next: NextFunction) {
    try {
      const eventId = eventIdParamSchema.parse(req.params.id);
      const validated = updateMyEventRegistrationSchema.parse(req.body);
      const registration = await TournamentService.registerAthlete(
        eventId,
        validated.athleteId || req.user!.id,
        {
          division: validated.division,
          divisionId: validated.divisionId,
          weightClass: validated.weightClass,
          arm: validated.arm,
          notes: validated.notes,
          allowUpdate: true,
        },
        { userId: req.user!.id, role: req.user!.role }
      );
      res.json(registration);
    } catch (error) {
      next(error);
    }
  }

  static async createEvent(req: Request, res: Response, next: NextFunction) {
    try {
      const validated = createEventSchema.parse(req.body);
      const organizerId = validated.organizerId || req.user!.id;
      const event = await TournamentService.createEvent(
        {
          ...validated,
          organizerId
        } as any,
        req.user!.id
      );
      res.status(201).json(event);
    } catch (error) {
      next(error);
    }
  }

  static async editEvent(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const validated = editEventSchema.parse(req.body);
      const event = await TournamentService.editEvent(id, validated, req.user!.id);
      res.json(event);
    } catch (error) {
      next(error);
    }
  }

  static async cancelEvent(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const event = await TournamentService.cancelEvent(id, req.user!.id);
      res.json(event);
    } catch (error) {
      next(error);
    }
  }

  static async deleteEvent(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const result = await TournamentService.deleteEvent(id, req.user!.id);
      res.json(result);
    } catch (error) {
      next(error);
    }
  }

  static async publishEvent(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const event = await TournamentService.publishEvent(id, req.user!.id);
      res.json(event);
    } catch (error) {
      next(error);
    }
  }

  static async completeEvent(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const event = await TournamentService.completeEvent(id, req.user!.id);
      res.json(event);
    } catch (error) {
      next(error);
    }
  }

  // Athlete Registration
  static async registerAthlete(req: Request, res: Response, next: NextFunction) {
    try {
      const validated = registerAthleteSchema.parse(req.body);
      const registration = await TournamentService.registerAthlete(
        validated.eventId,
        validated.athleteId,
        {
          division: validated.division,
          divisionId: validated.divisionId,
          weightClass: validated.weightClass,
          arm: validated.arm,
          notes: validated.notes,
          allowUpdate: validated.allowUpdate,
        },
        { userId: req.user!.id, role: req.user!.role }
      );
      res.status(201).json(registration);
    } catch (error) {
      next(error);
    }
  }

  static async approveRegistration(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const registration = await TournamentService.approveRegistration(id, req.user!.id);
      res.json(registration);
    } catch (error) {
      next(error);
    }
  }

  // Weigh-In System
  static async recordWeighIn(req: Request, res: Response, next: NextFunction) {
    try {
      const validated = recordWeighInSchema.parse(req.body);
      const weighIn = await TournamentService.recordWeighIn(
        validated.registrationId,
        validated.weight,
        req.user!.id
      );
      res.status(201).json(weighIn);
    } catch (error) {
      next(error);
    }
  }

  static async reassignRegistration(req: Request, res: Response, next: NextFunction) {
    try {
      const validated = reassignSchema.parse(req.body);
      const registration = await TournamentService.reassignRegistration(
        validated.registrationId,
        validated.newDivision,
        validated.newWeightClass,
        req.user!.id,
        validated.newArm
      );
      res.json(registration);
    } catch (error) {
      next(error);
    }
  }

  static async certifyWeighIn(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const result = await TournamentService.certifyWeighIn(id, req.user!.id);
      res.json(result);
    } catch (error) {
      next(error);
    }
  }

  // Seeding Engine & Brackets
  static async createBracket(req: Request, res: Response, next: NextFunction) {
    try {
      const validated = createBracketSchema.parse(req.body);
      const bracket = await TournamentService.createBracket(
        validated.eventId,
        validated.name,
        validated.format,
        validated.division,
        validated.weightClass,
        validated.arm,
        req.user!.id
      );
      res.status(201).json(bracket);
    } catch (error) {
      next(error);
    }
  }

  static async generateSeeds(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const seeds = await TournamentService.generateSeeds(id, req.user!.id);
      res.json(seeds);
    } catch (error) {
      next(error);
    }
  }

  static async overrideSeed(req: Request, res: Response, next: NextFunction) {
    try {
      const validated = overrideSeedSchema.parse(req.body);
      const result = await TournamentService.overrideSeed(
        validated.bracketId,
        validated.athleteId,
        validated.newPosition,
        req.user!.id
      );
      res.json(result);
    } catch (error) {
      next(error);
    }
  }

  static async lockSeeds(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const result = await TournamentService.lockSeeds(id, req.user!.id);
      res.json(result);
    } catch (error) {
      next(error);
    }
  }

  static async generateBracketMatches(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const result = await TournamentService.generateBracketMatches(id, req.user!.id);
      res.json(result);
    } catch (error) {
      next(error);
    }
  }

  // Match Queue & Table Management
  static async createTable(req: Request, res: Response, next: NextFunction) {
    try {
      const validated = createTableSchema.parse(req.body);
      const eventId = req.params.id || validated.eventId;
      if (!eventId) {
        throw new BadRequestError("Event ID is required to create a table.");
      }
      const table = await TournamentService.createTable(eventId, validated.name, req.user!.id);
      res.status(201).json(table);
    } catch (error) {
      next(error);
    }
  }

  static async assignReferee(req: Request, res: Response, next: NextFunction) {
    try {
      const validated = assignRefereeSchema.parse(req.body);
      const updated = await TournamentService.assignReferee(validated.matchId, validated.refereeId, req.user!.id);
      res.json(updated);
    } catch (error) {
      next(error);
    }
  }

  static async callMatchToTable(req: Request, res: Response, next: NextFunction) {
    try {
      const validated = callMatchSchema.parse(req.body);
      const updated = await TournamentService.callMatchToTable(validated.matchId, validated.tableId, req.user!.id);
      res.json(updated);
    } catch (error) {
      next(error);
    }
  }

  static async unassignMatch(req: Request, res: Response, next: NextFunction) {
    try {
      const validated = unassignMatchSchema.parse(req.body);
      const updated = await TournamentService.unassignMatch(validated.matchId, req.user!.id);
      res.json(updated);
    } catch (error) {
      next(error);
    }
  }

  static async queueMatch(req: Request, res: Response, next: NextFunction) {
    try {
      const validated = queueMatchSchema.parse(req.body);
      const queued = await TournamentService.queueMatchToTable(
        validated.tableId,
        validated.matchId,
        validated.position,
        req.user!.id
      );
      res.status(201).json(queued);
    } catch (error) {
      next(error);
    }
  }

  static async rebalanceQueue(req: Request, res: Response, next: NextFunction) {
    try {
      const validated = rebalanceQueueSchema.parse(req.body);
      const rebalanced = await TournamentService.rebalanceTableQueue(
        validated.matchId,
        validated.targetTableId,
        validated.targetPosition,
        req.user!.id
      );
      res.json(rebalanced);
    } catch (error) {
      next(error);
    }
  }

  static async submitMatchResult(req: Request, res: Response, next: NextFunction) {
    try {
      const validated = submitResultSchema.parse(req.body);
      const idempotencyKey =
        (req.headers["x-idempotency-key"] as string | undefined) ||
        validated.idempotencyKey;
      const updated = await TournamentService.submitMatchResult(
        validated.matchId,
        validated.winnerId,
        validated.scoreLine,
        req.user!.id,
        {
          submissionMode: validated.submissionMode,
          overrideReason: validated.overrideReason,
          idempotencyKey,
        }
      );
      res.json(updated);
    } catch (error: any) {
      if (error?.name === "MatchIntegrityError" && error?.payload) {
        const statusCode = error.statusCode || 409;
        return res.status(statusCode).json({
          success: false,
          type: "about:blank",
          title: "Conflict",
          status: statusCode,
          detail: error.payload.message || error.message,
          ...error.payload,
        });
      }
      next(error);
    }
  }

  // Reports
  static async getEventStats(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const stats = await TournamentService.getEventStats(id);
      res.json(stats);
    } catch (error) {
      next(error);
    }
  }

  static async getParticipationMetrics(req: Request, res: Response, next: NextFunction) {
    try {
      const metrics = await TournamentService.getParticipationMetrics();
      res.json(metrics);
    } catch (error) {
      next(error);
    }
  }

  static async getAwards(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const awards = await TournamentService.getAwards(id);
      res.json(awards);
    } catch (error) {
      next(error);
    }
  }

  static async getMedalTable(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const medals = await TournamentService.getMedalTable(id);
      res.json(medals);
    } catch (error) {
      next(error);
    }
  }

  static async getClubStandings(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const standings = await TournamentService.getClubStandings(id);
      res.json(standings);
    } catch (error) {
      next(error);
    }
  }

  static async getBracket(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const bracket = await TournamentService.getBracket(id);
      res.json(bracket);
    } catch (error) {
      next(error);
    }
  }

  static async listBrackets(req: Request, res: Response, next: NextFunction) {
    try {
      const list = await TournamentService.listBrackets();
      res.json(list);
    } catch (error) {
      next(error);
    }
  }

  static async patchEvent(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const event = await TournamentService.getEvent(id);
      if (!event) {
        throw new NotFoundError("Tournament event not found.");
      }

      const validated = editEventSchema.partial().parse(req.body);
      const updatedEvent = await TournamentService.editEvent(id, validated as any, req.user!.id);
      res.json(updatedEvent);
    } catch (error) {
      next(error);
    }
  }

  static async confirmManualPayment(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const actorId = req.user!.id;
      const actorRole = req.user!.role;

      const updatedReg = await TournamentService.confirmManualPayment(id, actorId, actorRole);
      res.json(updatedReg);
    } catch (error) {
      next(error);
    }
  }

  static async getPaymentOptions(req: Request, res: Response, next: NextFunction) {
    try {
      res.json(await TournamentPaymentService.getPaymentOptions(req.params.id));
    } catch (error) {
      next(error);
    }
  }

  static async updatePaymentConfig(req: Request, res: Response, next: NextFunction) {
    try {
      const validated = paymentConfigSchema.parse(req.body);
      res.json(await TournamentPaymentService.updatePaymentConfig(req.params.id, req.user!.id, validated));
    } catch (error) {
      next(error);
    }
  }

  static async submitPayment(req: Request, res: Response, next: NextFunction) {
    try {
      const validated = submitTournamentPaymentSchema.parse(req.body);
      const submission = await TournamentPaymentService.submitPayment({
        eventId: req.params.id,
        registrationId: validated.registrationId,
        athleteUserId: req.user!.id,
        method: validated.method as TournamentPaymentMethod,
        transactionReference: validated.transactionReference,
        receiptMimeType: validated.receiptMimeType,
        receiptImageBase64: validated.receiptImageBase64,
      });
      res.status(201).json(submission);
    } catch (error) {
      next(error);
    }
  }

  static async getMyPayment(req: Request, res: Response, next: NextFunction) {
    try {
      res.json(await TournamentPaymentService.getMyPayment(req.params.id, req.user!.id));
    } catch (error) {
      next(error);
    }
  }

  static async listEventPayments(req: Request, res: Response, next: NextFunction) {
    try {
      res.json(await TournamentPaymentService.listEventPayments(req.params.id, req.user!.id));
    } catch (error) {
      next(error);
    }
  }

  static async reviewPayment(req: Request, res: Response, next: NextFunction) {
    try {
      const validated = reviewTournamentPaymentSchema.parse(req.body);
      res.json(await TournamentPaymentService.reviewPayment({
        eventId: req.params.id,
        paymentId: req.params.paymentId,
        actorId: req.user!.id,
        decision: validated.decision,
        reason: validated.reason,
      }));
    } catch (error) {
      next(error);
    }
  }

  static async getEventRegistrations(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const event = await TournamentService.getEvent(id);
      if (!event) {
        throw new NotFoundError("Tournament event not found.");
      }

      await TournamentService.authorizeEventModification(event, req.user!.id, "view registrations for");

      const list = await TournamentService.getEventRegistrations(id);
      res.json(list);
    } catch (error) {
      next(error);
    }
  }

  static async listTables(req: Request, res: Response, next: NextFunction) {
    try {
      const eventId = typeof req.query.eventId === "string" ? req.query.eventId : undefined;
      const tables = await TournamentService.listTables(eventId);
      res.json(tables);
    } catch (error) {
      next(error);
    }
  }

  static async getEventTables(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const eventId = eventIdParamSchema.parse(id);
      const tables = await TournamentService.getEventTables(eventId);
      res.json(tables);
    } catch (error) {
      next(error);
    }
  }

  static async getEventMatches(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      await TournamentService.getEvent(id); // 404s when the event does not exist
      const matches = await TournamentService.getEventMatches(id);
      res.json(matches);
    } catch (error) {
      next(error);
    }
  }

  static async listEventDocuments(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const docs = await FederationCertificateService.listTournamentDocuments(id);
      res.json(docs);
    } catch (error) {
      next(error);
    }
  }

  static async getEventDocument(req: Request, res: Response, next: NextFunction) {
    try {
      const { id, documentId } = req.params;
      const doc = await FederationCertificateService.getTournamentDocument(id, documentId);
      res.json({ success: true, data: doc });
    } catch (error) {
      next(error);
    }
  }

  static async issueSanctionCertificate(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const user = (req as any).user;
      const result = await FederationCertificateService.issueSanctionCertificate(
        user.id,
        user.role,
        id
      );
      res.status(201).json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  static async getSanctionCertificateStatus(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const status = await FederationCertificateService.getEventSanctionCertificate(id);
      res.json({ success: true, data: status });
    } catch (error) {
      next(error);
    }
  }

  static async verifyEntranceQr(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const eventId = eventIdParamSchema.parse(id);
      const parsed = verifyProfileQrSchema.parse(req.body ?? {});
      const qrInput = (parsed.profileQrCode ?? parsed.qrPayload ?? parsed.qrCode ?? "").trim();
      if (!qrInput) {
        throw new BadRequestError("profileQrCode or qrPayload is required.");
      }
      const result = await TournamentService.verifyEntranceQr(
        eventId,
        qrInput,
        req.user!.id,
        parsed.accompanyingGuests ?? 0
      );
      res.json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  static async scanWeighInQr(req: Request, res: Response, next: NextFunction) {
    try {
      const { id } = req.params;
      const eventId = eventIdParamSchema.parse(id);
      const parsed = verifyProfileQrSchema.parse(req.body ?? {});
      const qrInput = (parsed.profileQrCode ?? parsed.qrPayload ?? parsed.qrCode ?? "").trim();
      if (!qrInput) {
        throw new BadRequestError("profileQrCode or qrPayload is required.");
      }
      const result = await TournamentService.scanWeighInQr(
        eventId,
        qrInput,
        req.user!.id
      );
      res.json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }

  static async verifyTableAthleteQr(req: Request, res: Response, next: NextFunction) {
    try {
      const { id, tableId } = req.params;
      const eventId = eventIdParamSchema.parse(id);
      const parsedTableId = z.string().uuid("Table ID must be a valid UUID").parse(tableId);
      const parsed = verifyProfileQrSchema.parse(req.body ?? {});
      const qrInput = (parsed.profileQrCode ?? parsed.qrPayload ?? parsed.qrCode ?? "").trim();
      if (!qrInput) {
        throw new BadRequestError("profileQrCode or qrPayload is required.");
      }
      const result = await TournamentService.verifyTableAthleteQr({
        eventId,
        tableId: parsedTableId,
        rawQrInput: qrInput,
        matchId: parsed.matchId,
        actorId: req.user!.id,
      });
      res.json({ success: true, data: result });
    } catch (error) {
      next(error);
    }
  }
}

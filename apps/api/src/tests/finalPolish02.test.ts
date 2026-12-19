import { describe, it, expect, beforeEach } from "vitest";
import { testDbStore } from "./setup.js";
import { UserRole } from "@armsphere/types";
import { TournamentService } from "../services/tournament.js";

const UUID_ORG = "11111111-1111-4111-8111-111111111102";
const UUID_OP = "22222222-2222-4222-8222-222222222202";

describe("FINAL-POLISH-02: Tournament createEvent idempotency & listEvents dedup", () => {
  beforeEach(() => {
    const now = new Date();
    testDbStore.users = [
      {
        id: UUID_OP,
        email: "op-fp02@armsphere.pk",
        role: UserRole.TOURNAMENT_OPERATOR,
        isActive: true,
        phoneVerificationStatus: "VERIFIED",
        phoneVerifiedAt: now,
      },
    ];
    testDbStore.organizations = [
      {
        id: UUID_ORG,
        name: "Pakistan Armwrestling League",
        slug: "pal",
        ownerUserId: UUID_OP,
      },
    ];
    testDbStore.events = [];
  });

  function buildPayload(overrides: Record<string, any> = {}) {
    const regStart = new Date(Date.now() + 86400000 * 1);
    const regEnd = new Date(Date.now() + 86400000 * 5);
    const startDate = new Date(Date.now() + 86400000 * 10);
    const endDate = new Date(Date.now() + 86400000 * 11);
    return {
      name: "Bazu E Pakistan",
      organizationId: UUID_ORG,
      organizerId: UUID_OP,
      province: "Punjab",
      city: "Lahore",
      venue: "Alhamra Hall",
      capacity: 64,
      registrationStart: regStart,
      registrationEnd: regEnd,
      startDate,
      endDate,
      status: "REGISTRATION_OPEN",
      entryFeePkr: 2000,
      step1Config: {
        organizationName: "Pakistan Armwrestling League",
      },
      ...overrides,
    };
  }

  it("returns the single existing row when createEvent is retried with the same idempotencyKey", async () => {
    const payload = buildPayload({
      idempotencyKey: "release_draft_fp02_idem",
      step1Config: {
        organizationName: "Pakistan Armwrestling League",
        idempotencyKey: "release_draft_fp02_idem",
        clientDraftId: "draft_fp02_1",
      },
    });

    const first = await TournamentService.createEvent(payload as any, UUID_OP);
    const second = await TournamentService.createEvent(
      {
        ...payload,
        capacity: 96,
      } as any,
      UUID_OP
    );

    expect(second.id).toBe(first.id);
    expect(second.capacity).toBe(96);
    expect(testDbStore.events).toHaveLength(1);
  });

  it("deduplicates retries matching clientDraftId even without top-level idempotencyKey", async () => {
    const first = await TournamentService.createEvent(
      buildPayload({
        step1Config: {
          organizationName: "Pakistan Armwrestling League",
          clientDraftId: "draft_fp02_client_only",
        },
      }) as any,
      UUID_OP
    );

    const second = await TournamentService.createEvent(
      buildPayload({
        name: "Bazu E Pakistan Updated",
        step1Config: {
          organizationName: "Pakistan Armwrestling League",
          clientDraftId: "draft_fp02_client_only",
        },
      }) as any,
      UUID_OP
    );

    expect(second.id).toBe(first.id);
    expect(second.name).toBe("Bazu E Pakistan Updated");
    expect(testDbStore.events).toHaveLength(1);
  });

  it("deduplicates exact duplicate retry signature (same owner, name, city, venue, startDate)", async () => {
    const base = buildPayload();
    const first = await TournamentService.createEvent(base as any, UUID_OP);
    const second = await TournamentService.createEvent(
      {
        ...base,
        name: "  bazu e pakistan  ",
        city: " lahore ",
        venue: "alhamra hall",
      } as any,
      UUID_OP
    );

    expect(second.id).toBe(first.id);
    expect(testDbStore.events).toHaveLength(1);
  });

  it("deduplicates listEvents output by canonical event id", async () => {
    const base = buildPayload();
    const created = await TournamentService.createEvent(base as any, UUID_OP);
    // Simulate a duplicated row sharing the same canonical event ID
    testDbStore.events.push({ ...testDbStore.events[0] });

    const listed = await TournamentService.listEvents({});
    const matching = listed.filter((e: any) => e.id === created.id);
    expect(matching).toHaveLength(1);
  });
});

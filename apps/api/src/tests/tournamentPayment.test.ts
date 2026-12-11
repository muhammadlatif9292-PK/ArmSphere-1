import { beforeEach, describe, expect, it } from "vitest";
import { testDbStore } from "./setup.js";
import { TournamentPaymentService } from "../services/tournamentPayment.js";
import { StorageService, testStorageTracker } from "../services/storage.js";
import { TournamentService } from "../services/tournament.js";
import { UserRole } from "@armsphere/types";

const EVENT_ID = "11111111-1111-1111-1111-111111111111";
const ORGANIZATION_ID = "22222222-2222-2222-2222-222222222222";
const ATHLETE_USER_ID = "33333333-3333-3333-3333-333333333333";
const ATHLETE_ID = "44444444-4444-4444-4444-444444444444";
const REGISTRATION_ID = "55555555-5555-5555-5555-555555555555";
const SECOND_REGISTRATION_ID = "55555555-5555-5555-5555-666666666666";
const PAYMENT_ID = "77777777-7777-7777-7777-777777777777";
const OPERATOR_ID = "99999999-9999-9999-9999-999999999999";
const JPEG_EXIF = Buffer.from([
  0xff, 0xd8, 0xff, 0xe1, 0x00, 0x08, 0x45, 0x58, 0x49, 0x46, 0x00, 0x00, 0xff, 0xd9,
]);

describe("Tournament PKR payments", () => {
  beforeEach(() => {
    testStorageTracker.reset();
    testDbStore.events = [{
      id: EVENT_ID,
      organizationId: ORGANIZATION_ID,
      organizerId: OPERATOR_ID,
      registrationFeeCents: 0,
      step1Config: {
        entryFeePkr: 2500,
        paymentConfig: {
          raastId: "03001234567",
          cashAtVenueEnabled: true,
        },
      },
    }];
    testDbStore.users = [
      { id: ATHLETE_USER_ID, fullName: "Test Athlete", isActive: true },
      { id: OPERATOR_ID, role: UserRole.TOURNAMENT_OPERATOR, isActive: true },
    ];
    testDbStore.athleteProfiles = [{
      id: ATHLETE_ID,
      userId: ATHLETE_USER_ID,
      displayName: "Test Athlete",
    }];
    testDbStore.eventRegistrations = [
      { id: REGISTRATION_ID, eventId: EVENT_ID, athleteId: ATHLETE_ID, status: "PENDING_PAYMENT" },
      { id: SECOND_REGISTRATION_ID, eventId: EVENT_ID, athleteId: ATHLETE_ID, status: "PENDING_PAYMENT" },
    ];
  });

  it("uses the manual payment path for PKR-priced events instead of creating Stripe intent", async () => {
    await TournamentService.createEvent({
      name: "PKR Test Tournament",
      startDate: new Date("2030-08-03T08:00:00Z"),
      endDate: new Date("2030-08-03T18:00:00Z"),
      registrationStart: new Date("2030-07-01T00:00:00Z"),
      registrationEnd: new Date("2030-07-20T23:59:59Z"),
      province: "Punjab",
      city: "Lahore",
      venue: "Test Venue",
      capacity: 64,
      entryFeePkr: 2500,
      registrationFeeCents: 250000,
      organizerId: OPERATOR_ID,
    }, OPERATOR_ID);

    expect(testDbStore.events[1].paymentMethod).toBe("MANUAL_QR");
  });

  it("normalizes references and rejects reuse for another registration in the same organization", async () => {
    const first = await TournamentPaymentService.submitPayment({
      eventId: EVENT_ID,
      registrationId: REGISTRATION_ID,
      athleteUserId: ATHLETE_USER_ID,
      method: "RAAST",
      transactionReference: " ab 1234 ",
      receiptMimeType: "image/jpeg",
      receiptImageBase64: JPEG_EXIF.toString("base64"),
    });

    expect(first.transactionReference).toBe("AB1234");
    expect(first.status).toBe("PENDING_VERIFICATION");
    expect(testStorageTracker.uploadedObjects.size).toBe(1);
    expect([...testStorageTracker.uploadedObjects.values()][0].size).toBe(4);

    await expect(TournamentPaymentService.submitPayment({
      eventId: EVENT_ID,
      registrationId: SECOND_REGISTRATION_ID,
      athleteUserId: ATHLETE_USER_ID,
      method: "RAAST",
      transactionReference: "AB1234",
      receiptMimeType: "image/jpeg",
      receiptImageBase64: JPEG_EXIF.toString("base64"),
    })).rejects.toThrow("already been submitted");

    expect(testStorageTracker.uploadedObjects.size).toBe(1);
    expect(testStorageTracker.deletedObjects).toHaveLength(1);
  });

  it("allows cash at venue without a transaction reference or receipt", async () => {
    const payment = await TournamentPaymentService.submitPayment({
      eventId: EVENT_ID,
      registrationId: REGISTRATION_ID,
      athleteUserId: ATHLETE_USER_ID,
      method: "CASH_AT_VENUE",
    });

    expect(payment.status).toBe("CASH_DUE_AT_VENUE");
    expect(payment.transactionReference).toBeNull();
    expect(payment.receiptImageKey).toBeNull();
    expect(testStorageTracker.uploadedObjects.size).toBe(0);
  });

  it("reports unpaid status before any submission exists", async () => {
    const payment = await TournamentPaymentService.getMyPayment(
      EVENT_ID,
      ATHLETE_USER_ID,
    );

    expect(payment?.status).toBe("UNPAID");
    expect(payment?.amountPkr).toBe(2500);
  });

  it("blocks the legacy manual-confirmation path for PKR events", async () => {
    await expect(TournamentService.confirmManualPayment(
      REGISTRATION_ID,
      OPERATOR_ID,
      UserRole.TOURNAMENT_OPERATOR,
    )).rejects.toThrow("verified through a payment submission");
  });

  it("rejects cross-athlete submissions and invalid receipt signatures", async () => {
    await expect(TournamentPaymentService.submitPayment({
      eventId: EVENT_ID,
      registrationId: REGISTRATION_ID,
      athleteUserId: "88888888-8888-8888-8888-888888888888",
      method: "RAAST",
      transactionReference: "AB1234",
      receiptMimeType: "image/jpeg",
      receiptImageBase64: JPEG_EXIF.toString("base64"),
    })).rejects.toThrow("own tournament registration");

    await expect(StorageService.uploadPrivatePaymentReceipt(
      "image/jpeg",
      Buffer.from("not a jpeg"),
    )).rejects.toThrow("does not match");
    expect(testStorageTracker.uploadedObjects.size).toBe(0);
  });

  it("verifies payments, advances registration, and records an audit event", async () => {
    testDbStore.tournamentPaymentSubmissions = [{
      id: PAYMENT_ID,
      registrationId: REGISTRATION_ID,
      tournamentId: EVENT_ID,
      athleteId: ATHLETE_ID,
      organizationId: ORGANIZATION_ID,
      method: "RAAST",
      amountPkr: 2500,
      transactionReference: "AB1234",
      status: "PENDING_VERIFICATION",
    }];

    const reviewed = await TournamentPaymentService.reviewPayment({
      eventId: EVENT_ID,
      paymentId: PAYMENT_ID,
      actorId: ORGANIZATION_ID,
      decision: "APPROVE",
    });

    expect(reviewed.status).toBe("VERIFIED");
    expect(testDbStore.eventRegistrations[0].status).toBe("PENDING");
    expect(testDbStore.eventRegistrations[0].paymentConfirmedByOrganizer).toBe(true);
    expect(testDbStore.auditEvents).toHaveLength(1);
    expect(testDbStore.auditEvents[0].action).toBe("PAYMENT_VERIFIED");
    expect(testDbStore.notifications).toHaveLength(1);
  });

  it("requires a reason to reject a payment and refuses unauthorized review", async () => {
    testDbStore.tournamentPaymentSubmissions = [{
      id: PAYMENT_ID,
      registrationId: REGISTRATION_ID,
      tournamentId: EVENT_ID,
      athleteId: ATHLETE_ID,
      organizationId: ORGANIZATION_ID,
      method: "RAAST",
      amountPkr: 2500,
      transactionReference: "AB1234",
      status: "PENDING_VERIFICATION",
    }];

    await expect(TournamentPaymentService.reviewPayment({
      eventId: EVENT_ID,
      paymentId: PAYMENT_ID,
      actorId: ORGANIZATION_ID,
      decision: "REJECT",
    })).rejects.toThrow("reason is required");

    await expect(TournamentPaymentService.reviewPayment({
      eventId: EVENT_ID,
      paymentId: PAYMENT_ID,
      actorId: ATHLETE_USER_ID,
      decision: "APPROVE",
    })).rejects.toThrow("organizer");
    expect(testDbStore.tournamentPaymentSubmissions[0].status).toBe("PENDING_VERIFICATION");
  });
});

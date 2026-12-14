import { describe, it, expect, beforeEach } from "vitest";
import request from "supertest";
import { testDbStore } from "./setup.js";
import { app } from "../app.js";
import { generateAccessToken } from "@armsphere/cryptography";
import { UserRole } from "@armsphere/types";
import env from "../config/env.js";
import { testStorageTracker, stripExif, stripPngMetadata } from "../services/storage.js";
import { PkrTournamentPaymentService } from "../services/pkrTournamentPayment.js";

const USER_ORGANIZER = "10000000-0000-4000-8000-000000000001";
const USER_ATHLETE_A = "10000000-0000-4000-8000-000000000002";
const USER_ATHLETE_B = "10000000-0000-4000-8000-000000000003";
const USER_OTHER_ATHLETE = "10000000-0000-4000-8000-000000000004";
const USER_ADMIN = "10000000-0000-4000-8000-000000000005";

const PROFILE_ATHLETE_A = "20000000-0000-4000-8000-000000000002";
const PROFILE_ATHLETE_B = "20000000-0000-4000-8000-000000000003";
const PROFILE_OTHER = "20000000-0000-4000-8000-000000000004";

const ORG_ID = "30000000-0000-4000-8000-000000000001";
const EVENT_PAID_ORG = "40000000-0000-4000-8000-000000000001";
const EVENT_PAID_ORG_2 = "40000000-0000-4000-8000-000000000002";
const EVENT_PAID_NO_ORG = "40000000-0000-4000-8000-000000000003";
const EVENT_FREE = "40000000-0000-4000-8000-000000000004";

const REG_A = "50000000-0000-4000-8000-000000000001";
const REG_B = "50000000-0000-4000-8000-000000000002";
const REG_A_NO_ORG = "50000000-0000-4000-8000-000000000003";
const REG_B_NO_ORG = "50000000-0000-4000-8000-000000000004";
const REG_FREE = "50000000-0000-4000-8000-000000000005";

function authHeader(role: UserRole, userId: string) {
  const token = generateAccessToken(
    userId,
    `${userId}@armsphere.pk`,
    role,
    env.JWT_ACCESS_SECRET
  );
  return `Bearer ${token}`;
}

function buildValidJpegWithExifBase64(): string {
  const soi = Buffer.from([0xff, 0xd8]);
  const exifPayload = Buffer.from("Exif\0\0MM\0*\0\0\0\x08SECRET_GPS_TAG");
  const app1Len = Buffer.alloc(2);
  app1Len.writeUInt16BE(exifPayload.length + 2, 0);
  const app1 = Buffer.concat([Buffer.from([0xff, 0xe1]), app1Len, exifPayload]);
  const sosAndData = Buffer.from([0xff, 0xda, 0x00, 0x08, 0x01, 0x01, 0x00, 0x00, 0x3f, 0x00, 0xaa, 0xbb]);
  const eoi = Buffer.from([0xff, 0xd9]);
  return Buffer.concat([soi, app1, sosAndData, eoi]).toString("base64");
}

function buildValidPngWithTextChunkBase64(): string {
  const sig = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  const makeChunk = (type: string, data: Buffer) => {
    const len = Buffer.alloc(4);
    len.writeUInt32BE(data.length, 0);
    const typeBuf = Buffer.from(type, "ascii");
    const crc = Buffer.alloc(4);
    return Buffer.concat([len, typeBuf, data, crc]);
  };
  const ihdr = makeChunk("IHDR", Buffer.alloc(13, 1));
  const text = makeChunk("tEXt", Buffer.from("Author\0SecretPhoneNumber"));
  const idat = makeChunk("IDAT", Buffer.from([0x78, 0x9c, 0x03, 0x00, 0x00, 0x00, 0x00, 0x01]));
  const iend = makeChunk("IEND", Buffer.alloc(0));
  return Buffer.concat([sig, ihdr, text, idat, iend]).toString("base64");
}

describe("PKR Manual Tournament Payment Flow (v1)", () => {
  beforeEach(() => {
    testStorageTracker.reset();
    const verifiedAt = new Date();
    testDbStore.users = [
      { id: USER_ORGANIZER, fullName: "Lahore Director", role: UserRole.PROVINCIAL_DIRECTOR, phoneVerificationStatus: "VERIFIED", phoneVerifiedAt: verifiedAt, verificationStatus: "VERIFIED" },
      { id: USER_ATHLETE_A, fullName: "Hamza Khan", role: UserRole.ATHLETE, phoneVerificationStatus: "VERIFIED", phoneVerifiedAt: verifiedAt, verificationStatus: "VERIFIED" },
      { id: USER_ATHLETE_B, fullName: "Bilal Ahmed", role: UserRole.ATHLETE, phoneVerificationStatus: "VERIFIED", phoneVerifiedAt: verifiedAt, verificationStatus: "VERIFIED" },
      { id: USER_OTHER_ATHLETE, fullName: "Intruder User", role: UserRole.ATHLETE, phoneVerificationStatus: "VERIFIED", phoneVerifiedAt: verifiedAt, verificationStatus: "VERIFIED" },
      { id: USER_ADMIN, fullName: "National Admin", role: UserRole.SYSTEM_ADMIN, phoneVerificationStatus: "VERIFIED", phoneVerifiedAt: verifiedAt, verificationStatus: "VERIFIED" },
    ];
    testDbStore.athleteVerifications = [
      { id: "iv-a", athleteId: USER_ATHLETE_A, status: "VERIFIED", verifiedAt, dateOfBirth: "1996-05-10" },
      { id: "iv-b", athleteId: USER_ATHLETE_B, status: "VERIFIED", verifiedAt, dateOfBirth: "1995-03-20" },
      { id: "iv-other", athleteId: USER_OTHER_ATHLETE, status: "VERIFIED", verifiedAt, dateOfBirth: "1997-07-11" },
    ];
    testDbStore.athleteProfiles = [
      { id: PROFILE_ATHLETE_A, userId: USER_ATHLETE_A, displayName: "Hamza Khan", gender: "MALE", leftArmElo: 1400, rightArmElo: 1450, isActive: true },
      { id: PROFILE_ATHLETE_B, userId: USER_ATHLETE_B, displayName: "Bilal Ahmed", gender: "MALE", leftArmElo: 1350, rightArmElo: 1380, isActive: true },
      { id: PROFILE_OTHER, userId: USER_OTHER_ATHLETE, displayName: "Intruder User", gender: "MALE", leftArmElo: 1200, rightArmElo: 1200, isActive: true },
    ];
    testDbStore.organizations = [
      {
        id: ORG_ID,
        name: "Punjab Armwrestling League",
        slug: "punjab-armwrestling-league",
        ownerUserId: USER_ORGANIZER,
        pkrPaymentConfig: {
          raastId: "03001112222",
          bankName: "Meezan Bank",
          bankIban: "PK36MEZN0002140105123456",
          bankAccountTitle: "Punjab Armwrestling League",
          allowCashAtVenue: true,
          paymentInstructions: "Include your registered name in remarks.",
        },
      },
    ];
    testDbStore.events = [
      {
        id: EVENT_PAID_ORG,
        name: "Lahore Open Championship 2026",
        organizationId: ORG_ID,
        organizerId: USER_ORGANIZER,
        status: "PUBLISHED",
        entryFeePkr: 2500,
        registrationFeeCents: 250000,
        paymentMethod: "PKR_MANUAL",
        capacity: 64,
        province: "Punjab",
        city: "Lahore",
        venue: "Nishtar Park Sports Complex",
        startDate: new Date(Date.now() + 86400000 * 5),
        endDate: new Date(Date.now() + 86400000 * 6),
        registrationStart: new Date(Date.now() - 3600000),
        registrationEnd: new Date(Date.now() + 86400000 * 4),
        pkrPaymentConfig: {
          easypaisaNumber: "03459998877",
        },
      },
      {
        id: EVENT_PAID_ORG_2,
        name: "Islamabad Pro Series 2026",
        organizationId: ORG_ID,
        organizerId: USER_ORGANIZER,
        status: "PUBLISHED",
        entryFeePkr: 3000,
        registrationFeeCents: 300000,
        paymentMethod: "PKR_MANUAL",
        capacity: 64,
        province: "Islamabad",
        city: "Islamabad",
        venue: "Jinnah Sports Complex",
        startDate: new Date(Date.now() + 86400000 * 10),
        endDate: new Date(Date.now() + 86400000 * 11),
        registrationStart: new Date(Date.now() - 3600000),
        registrationEnd: new Date(Date.now() + 86400000 * 9),
      },
      {
        id: EVENT_PAID_NO_ORG,
        name: "Standalone Karachi Table Clash",
        organizationId: null,
        organizerId: USER_ORGANIZER,
        status: "PUBLISHED",
        entryFeePkr: 1500,
        registrationFeeCents: 150000,
        paymentMethod: "PKR_MANUAL",
        capacity: 32,
        province: "Sindh",
        city: "Karachi",
        venue: "Karachi Gymkhana",
        startDate: new Date(Date.now() + 86400000 * 7),
        endDate: new Date(Date.now() + 86400000 * 8),
        registrationStart: new Date(Date.now() - 3600000),
        registrationEnd: new Date(Date.now() + 86400000 * 6),
        pkrPaymentConfig: {
          jazzcashNumber: "03017776655",
          allowCashAtVenue: false,
        },
      },
      {
        id: EVENT_FREE,
        name: "Free Community Pullers Cup",
        organizationId: ORG_ID,
        organizerId: USER_ORGANIZER,
        status: "PUBLISHED",
        entryFeePkr: 0,
        registrationFeeCents: 0,
        paymentMethod: "PKR_MANUAL",
        capacity: 64,
        province: "Punjab",
        city: "Multan",
        venue: "Multan Sports Hall",
        startDate: new Date(Date.now() + 86400000 * 3),
        endDate: new Date(Date.now() + 86400000 * 4),
        registrationStart: new Date(Date.now() - 3600000),
        registrationEnd: new Date(Date.now() + 86400000 * 2),
      },
    ];
    testDbStore.eventRegistrations = [
      {
        id: REG_A,
        eventId: EVENT_PAID_ORG,
        athleteId: PROFILE_ATHLETE_A,
        athleteFullName: "Hamza Khan",
        division: "SENIOR",
        weightClass: "85kg",
        arm: "RIGHT",
        status: "PENDING_PAYMENT",
        paymentStatus: "AWAITING_SUBMISSION",
        paymentAmountPkr: 2500,
        guestCount: 1,
        paymentConfirmedByOrganizer: false,
      },
      {
        id: REG_B,
        eventId: EVENT_PAID_ORG_2,
        athleteId: PROFILE_ATHLETE_B,
        athleteFullName: "Bilal Ahmed",
        division: "SENIOR",
        weightClass: "95kg",
        arm: "RIGHT",
        status: "PENDING_PAYMENT",
        paymentStatus: "AWAITING_SUBMISSION",
        paymentAmountPkr: 3000,
        guestCount: 0,
        paymentConfirmedByOrganizer: false,
      },
      {
        id: REG_A_NO_ORG,
        eventId: EVENT_PAID_NO_ORG,
        athleteId: PROFILE_ATHLETE_A,
        athleteFullName: "Hamza Khan",
        division: "SENIOR",
        weightClass: "85kg",
        arm: "LEFT",
        status: "PENDING_PAYMENT",
        paymentStatus: "AWAITING_SUBMISSION",
        paymentAmountPkr: 1500,
        guestCount: 0,
        paymentConfirmedByOrganizer: false,
      },
      {
        id: REG_B_NO_ORG,
        eventId: EVENT_PAID_NO_ORG,
        athleteId: PROFILE_ATHLETE_B,
        athleteFullName: "Bilal Ahmed",
        division: "SENIOR",
        weightClass: "85kg",
        arm: "LEFT",
        status: "PENDING_PAYMENT",
        paymentStatus: "AWAITING_SUBMISSION",
        paymentAmountPkr: 1500,
        guestCount: 0,
        paymentConfirmedByOrganizer: false,
      },
      {
        id: REG_FREE,
        eventId: EVENT_FREE,
        athleteId: PROFILE_ATHLETE_A,
        athleteFullName: "Hamza Khan",
        division: "SENIOR",
        weightClass: "85kg",
        arm: "RIGHT",
        status: "APPROVED",
        paymentStatus: "FREE",
        paymentAmountPkr: 0,
        guestCount: 0,
        paymentConfirmedByOrganizer: false,
      },
    ];
  });

  it("1. Organizer payment config save/read works with org default inheritance & blocks non-organizers", async () => {
    const forbidden = await request(app)
      .put(`/tournaments/events/${EVENT_PAID_ORG}/payment-config`)
      .set("Authorization", authHeader(UserRole.ATHLETE, USER_ATHLETE_A))
      .send({ raastId: "03009999999" });
    expect(forbidden.status).toBe(403);

    const updateRes = await request(app)
      .put(`/tournaments/events/${EVENT_PAID_ORG}/payment-config`)
      .set("Authorization", authHeader(UserRole.PROVINCIAL_DIRECTOR, USER_ORGANIZER))
      .send({
        entryFeePkr: 2500,
        easypaisaNumber: "03451234567",
        allowCashAtVenue: true,
        paymentInstructions: "Send exact PKR 2,500 only.",
      });
    expect(updateRes.status).toBe(200);
    expect(updateRes.body.data.effectiveConfig.easypaisaNumber).toBe("03451234567");
    expect(updateRes.body.data.effectiveConfig.raastId).toBe("03001112222");
    expect(updateRes.body.data.effectiveConfig.bankIban).toBe("PK36MEZN0002140105123456");

    const optionsRes = await request(app)
      .get(`/tournaments/events/${EVENT_PAID_ORG}/payment-options`)
      .set("Authorization", authHeader(UserRole.ATHLETE, USER_ATHLETE_A));
    expect(optionsRes.status).toBe(200);
    expect(optionsRes.body.data.isFree).toBe(false);
    expect(optionsRes.body.data.entryFeePkr).toBe(2500);
    const methods = optionsRes.body.data.enabledMethods.map((m: any) => m.method);
    expect(methods).toContain("RAAST");
    expect(methods).toContain("EASYPAISA");
    expect(methods).toContain("BANK_IBFT");
    expect(methods).toContain("CASH_AT_VENUE");
    expect(methods).not.toContain("JAZZCASH");

    expect(
      testDbStore.auditEvents.some((e) => e.action === "PKR_PAYMENT_CONFIG_UPDATED")
    ).toBe(true);
  });

  it("2. Free (0 PKR) tournament bypasses payment completely and rejects manual payment submission", async () => {
    const opts = await request(app)
      .get(`/tournaments/events/${EVENT_FREE}/payment-options`)
      .set("Authorization", authHeader(UserRole.ATHLETE, USER_ATHLETE_A));
    expect(opts.status).toBe(200);
    expect(opts.body.data.isFree).toBe(true);
    expect(opts.body.data.entryFeePkr).toBe(0);
    expect(opts.body.data.enabledMethods).toEqual([]);

    const submitFree = await request(app)
      .post(`/tournaments/events/${EVENT_FREE}/payments/submit`)
      .set("Authorization", authHeader(UserRole.ATHLETE, USER_ATHLETE_A))
      .send({
        registrationId: REG_FREE,
        paymentMethod: "CASH_AT_VENUE",
      });
    expect(submitFree.status).toBe(400);
  });

  it("3. Electronic PKR transfer enforces WO-02, ownership, enabled methods, magic bytes, EXIF/PNG stripping, private bucket, and PENDING_VERIFICATION", async () => {
    // Ownership violation
    const wrongOwner = await request(app)
      .post(`/tournaments/events/${EVENT_PAID_ORG}/payments/submit`)
      .set("Authorization", authHeader(UserRole.ATHLETE, USER_OTHER_ATHLETE))
      .send({
        registrationId: REG_A,
        paymentMethod: "EASYPAISA",
        transactionReference: "EP-11122233",
        receiptImageBase64: buildValidJpegWithExifBase64(),
        receiptMimeType: "image/jpeg",
      });
    expect(wrongOwner.status).toBe(403);

    // Disabled method violation
    const disabledMethod = await request(app)
      .post(`/tournaments/events/${EVENT_PAID_ORG}/payments/submit`)
      .set("Authorization", authHeader(UserRole.ATHLETE, USER_ATHLETE_A))
      .send({
        registrationId: REG_A,
        paymentMethod: "JAZZCASH",
        transactionReference: "JC-99887766",
        receiptImageBase64: buildValidJpegWithExifBase64(),
        receiptMimeType: "image/jpeg",
      });
    expect(disabledMethod.status).toBe(400);

    // Fake file magic bytes rejected
    const fakeImage = await request(app)
      .post(`/tournaments/events/${EVENT_PAID_ORG}/payments/submit`)
      .set("Authorization", authHeader(UserRole.ATHLETE, USER_ATHLETE_A))
      .send({
        registrationId: REG_A,
        paymentMethod: "EASYPAISA",
        transactionReference: "EP-55443322",
        receiptImageBase64: Buffer.from("NOT_A_REAL_JPEG_PAYLOAD").toString("base64"),
        receiptMimeType: "image/jpeg",
      });
    expect(fakeImage.status).toBe(400);

    // Verify EXIF & PNG stripping directly
    const rawJpeg = Buffer.from(buildValidJpegWithExifBase64(), "base64");
    expect(rawJpeg.toString("latin1")).toContain("SECRET_GPS_TAG");
    const strippedJpeg = stripExif(rawJpeg);
    expect(strippedJpeg.toString("latin1")).not.toContain("SECRET_GPS_TAG");

    const rawPng = Buffer.from(buildValidPngWithTextChunkBase64(), "base64");
    expect(rawPng.toString("latin1")).toContain("SecretPhoneNumber");
    const strippedPng = stripPngMetadata(rawPng);
    expect(strippedPng.toString("latin1")).not.toContain("SecretPhoneNumber");

    // Valid electronic submission
    const okRes = await request(app)
      .post(`/tournaments/events/${EVENT_PAID_ORG}/payments/submit`)
      .set("Authorization", authHeader(UserRole.ATHLETE, USER_ATHLETE_A))
      .send({
        registrationId: REG_A,
        paymentMethod: "EASYPAISA",
        transactionReference: " ep-7788 9900 ",
        receiptImageBase64: buildValidJpegWithExifBase64(),
        receiptMimeType: "image/jpeg",
      });
    expect(okRes.status).toBe(201);
    expect(okRes.body.data.submission.status).toBe("PENDING_VERIFICATION");
    expect(okRes.body.data.submission.normalizedReference).toBe("EP77889900");
    expect(okRes.body.data.submission.amountPkr).toBe(2500);
    expect(okRes.body.data.submission.hasReceipt).toBe(true);
    const storedSub = testDbStore.manualPaymentSubmissions.find(
      (s) => s.id === okRes.body.data.submission.id
    );
    expect(storedSub?.receiptFileKey).toMatch(
      new RegExp(`^payment-receipts/${EVENT_PAID_ORG}/${REG_A}/.+\\.jpg$`)
    );
    expect(testStorageTracker.uploadedObjects.size).toBe(1);

    const reg = testDbStore.eventRegistrations.find((r) => r.id === REG_A);
    expect(reg?.paymentStatus).toBe("PENDING_VERIFICATION");
    expect(reg?.status).toBe("PENDING_PAYMENT");
  });

  it("4. Cleans up private storage object when DB write fails after receipt upload", async () => {
    await expect(
      PkrTournamentPaymentService.submitManualPayment({
        eventId: EVENT_PAID_ORG,
        registrationId: REG_A,
        callerUserId: USER_ATHLETE_A,
        paymentMethod: "RAAST",
        reference: "RAAST-FAIL-TEST-01",
        receiptImageBase64: buildValidPngWithTextChunkBase64(),
        receiptMimeType: "image/png",
        __simulateDbFailureAfterUpload: true,
      })
    ).rejects.toThrow("Simulated database persistence failure after receipt upload");

    expect(testStorageTracker.uploadedObjects.size).toBe(0);
    expect(testStorageTracker.deletedObjects.length).toBe(1);
    expect(testStorageTracker.deletedObjects[0].fileKey).toMatch(
      new RegExp(`^payment-receipts/${EVENT_PAID_ORG}/${REG_A}/.+\\.png$`)
    );
  });

  it("5. Blocks duplicate TID across same org AND across same event with null orgId (including normalized variants & concurrent race), and allows resubmission after REJECTED", async () => {
    const first = await request(app)
      .post(`/tournaments/events/${EVENT_PAID_ORG}/payments/submit`)
      .set("Authorization", authHeader(UserRole.ATHLETE, USER_ATHLETE_A))
      .send({
        registrationId: REG_A,
        paymentMethod: "RAAST",
        transactionReference: "tid-991 223",
        receiptImageBase64: buildValidJpegWithExifBase64(),
        receiptMimeType: "image/jpeg",
      });
    expect(first.status).toBe(201);

    const dupAcrossOrg = await request(app)
      .post(`/tournaments/events/${EVENT_PAID_ORG_2}/payments/submit`)
      .set("Authorization", authHeader(UserRole.ATHLETE, USER_ATHLETE_B))
      .send({
        registrationId: REG_B,
        paymentMethod: "RAAST",
        transactionReference: "TID991223",
        receiptImageBase64: buildValidJpegWithExifBase64(),
        receiptMimeType: "image/jpeg",
      });
    expect(dupAcrossOrg.status).toBe(409);

    const [r1, r2] = await Promise.all([
      request(app)
        .post(`/tournaments/events/${EVENT_PAID_NO_ORG}/payments/submit`)
        .set("Authorization", authHeader(UserRole.ATHLETE, USER_ATHLETE_A))
        .send({
          registrationId: REG_A_NO_ORG,
          paymentMethod: "JAZZCASH",
          transactionReference: "JC-RACE-5555",
          receiptImageBase64: buildValidPngWithTextChunkBase64(),
          receiptMimeType: "image/png",
        }),
      request(app)
        .post(`/tournaments/events/${EVENT_PAID_NO_ORG}/payments/submit`)
        .set("Authorization", authHeader(UserRole.ATHLETE, USER_ATHLETE_B))
        .send({
          registrationId: REG_B_NO_ORG,
          paymentMethod: "JAZZCASH",
          transactionReference: "jc race 5555",
          receiptImageBase64: buildValidPngWithTextChunkBase64(),
          receiptMimeType: "image/png",
        }),
    ]);
    const statuses = [r1.status, r2.status].sort();
    expect(statuses).toEqual([201, 409]);

    const rejectRes = await request(app)
      .post(`/tournaments/payments/${first.body.data.submission.id}/review`)
      .set("Authorization", authHeader(UserRole.PROVINCIAL_DIRECTOR, USER_ORGANIZER))
      .send({
        decision: "REJECT",
        rejectionReason: "Receipt screenshot was cropped; TID not visible.",
      });
    expect(rejectRes.status).toBe(200);
    expect(rejectRes.body.data.submission.status).toBe("REJECTED");

    const resubmit = await request(app)
      .post(`/tournaments/events/${EVENT_PAID_ORG}/payments/submit`)
      .set("Authorization", authHeader(UserRole.ATHLETE, USER_ATHLETE_A))
      .send({
        registrationId: REG_A,
        paymentMethod: "RAAST",
        transactionReference: "TID-991223",
        receiptImageBase64: buildValidJpegWithExifBase64(),
        receiptMimeType: "image/jpeg",
      });
    expect(resubmit.status).toBe(201);
    expect(resubmit.body.data.submission.status).toBe("PENDING_VERIFICATION");
  });

  it("6. CASH_AT_VENUE requires no TID/receipt, transitions to CASH_DUE_AT_VENUE, and organizer confirms cash collection -> VERIFIED + APPROVED", async () => {
    const cashDisabled = await request(app)
      .post(`/tournaments/events/${EVENT_PAID_NO_ORG}/payments/submit`)
      .set("Authorization", authHeader(UserRole.ATHLETE, USER_ATHLETE_A))
      .send({
        registrationId: REG_A_NO_ORG,
        paymentMethod: "CASH_AT_VENUE",
      });
    expect(cashDisabled.status).toBe(400);

    const cashSubmit = await request(app)
      .post(`/tournaments/events/${EVENT_PAID_ORG}/payments/submit`)
      .set("Authorization", authHeader(UserRole.ATHLETE, USER_ATHLETE_A))
      .send({
        registrationId: REG_A,
        paymentMethod: "CASH_AT_VENUE",
      });
    expect(cashSubmit.status).toBe(201);
    expect(cashSubmit.body.data.submission.status).toBe("CASH_DUE_AT_VENUE");
    expect(cashSubmit.body.data.submission.hasReceipt).toBe(false);
    expect(cashSubmit.body.data.submission.normalizedReference).toBeNull();

    const nonOrgConfirm = await request(app)
      .post(`/tournaments/payments/${cashSubmit.body.data.submission.id}/confirm-cash`)
      .set("Authorization", authHeader(UserRole.ATHLETE, USER_ATHLETE_A))
      .send({});
    expect(nonOrgConfirm.status).toBe(403);

    const confirmCash = await request(app)
      .post(`/tournaments/payments/${cashSubmit.body.data.submission.id}/confirm-cash`)
      .set("Authorization", authHeader(UserRole.PROVINCIAL_DIRECTOR, USER_ORGANIZER))
      .send({});
    expect(confirmCash.status).toBe(200);
    expect(confirmCash.body.data.submission.status).toBe("VERIFIED");

    const reg = testDbStore.eventRegistrations.find((r) => r.id === REG_A);
    expect(reg?.status).toBe("APPROVED");
    expect(reg?.paymentStatus).toBe("VERIFIED");
    expect(reg?.paymentConfirmedByOrganizer).toBe(true);

    const auditsBefore = testDbStore.auditEvents.length;
    const notifsBefore = testDbStore.notifications.length;
    const repeatConfirm = await request(app)
      .post(`/tournaments/payments/${cashSubmit.body.data.submission.id}/confirm-cash`)
      .set("Authorization", authHeader(UserRole.PROVINCIAL_DIRECTOR, USER_ORGANIZER))
      .send({});
    expect(repeatConfirm.status).toBe(200);
    expect(repeatConfirm.body.data.idempotent).toBe(true);
    expect(testDbStore.auditEvents.length).toBe(auditsBefore);
    expect(testDbStore.notifications.length).toBe(notifsBefore);
  });

  it("7. Private receipt signed URL is accessible ONLY to submitting athlete & event organizer/admin, never to unrelated users", async () => {
    const sub = await request(app)
      .post(`/tournaments/events/${EVENT_PAID_ORG}/payments/submit`)
      .set("Authorization", authHeader(UserRole.ATHLETE, USER_ATHLETE_A))
      .send({
        registrationId: REG_A,
        paymentMethod: "EASYPAISA",
        transactionReference: "EP-SIGNED-001",
        receiptImageBase64: buildValidJpegWithExifBase64(),
        receiptMimeType: "image/jpeg",
      });
    expect(sub.status).toBe(201);

    const athleteUrl = await request(app)
      .get(`/tournaments/payments/${sub.body.data.submission.id}/receipt-url`)
      .set("Authorization", authHeader(UserRole.ATHLETE, USER_ATHLETE_A));
    expect(athleteUrl.status).toBe(200);
    expect(athleteUrl.body.data.signedUrl).toContain("payment-receipts/");
    expect(athleteUrl.body.data.expiresInSeconds).toBe(180);

    const organizerUrl = await request(app)
      .get(`/tournaments/payments/${sub.body.data.submission.id}/receipt-url`)
      .set("Authorization", authHeader(UserRole.PROVINCIAL_DIRECTOR, USER_ORGANIZER));
    expect(organizerUrl.status).toBe(200);

    const adminUrl = await request(app)
      .get(`/tournaments/payments/${sub.body.data.submission.id}/receipt-url`)
      .set("Authorization", authHeader(UserRole.SYSTEM_ADMIN, USER_ADMIN));
    expect(adminUrl.status).toBe(200);

    const intruderUrl = await request(app)
      .get(`/tournaments/payments/${sub.body.data.submission.id}/receipt-url`)
      .set("Authorization", authHeader(UserRole.ATHLETE, USER_OTHER_ATHLETE));
    expect(intruderUrl.status).toBe(403);
  });

  it("8. Organizer review enforces reject reason, idempotency, state-transition locks, audit ledger, and semantic athlete notifications", async () => {
    const sub = await request(app)
      .post(`/tournaments/events/${EVENT_PAID_ORG}/payments/submit`)
      .set("Authorization", authHeader(UserRole.ATHLETE, USER_ATHLETE_A))
      .send({
        registrationId: REG_A,
        paymentMethod: "BANK_IBFT",
        transactionReference: "IBFT-2026-8801",
        receiptImageBase64: buildValidJpegWithExifBase64(),
        receiptMimeType: "image/jpeg",
      });
    expect(sub.status).toBe(201);

    const badReject = await request(app)
      .post(`/tournaments/payments/${sub.body.data.submission.id}/review`)
      .set("Authorization", authHeader(UserRole.PROVINCIAL_DIRECTOR, USER_ORGANIZER))
      .send({ decision: "REJECT", rejectionReason: " " });
    expect(badReject.status).toBe(400);

    const approveRes = await request(app)
      .post(`/tournaments/payments/${sub.body.data.submission.id}/review`)
      .set("Authorization", authHeader(UserRole.PROVINCIAL_DIRECTOR, USER_ORGANIZER))
      .send({ decision: "APPROVE" });
    expect(approveRes.status).toBe(200);
    expect(approveRes.body.data.submission.status).toBe("VERIFIED");
    expect(
      testDbStore.notifications.some(
        (n) => n.userId === USER_ATHLETE_A && n.metadata?.type === "PAYMENT_VERIFIED"
      )
    ).toBe(true);

    const auditCount = testDbStore.auditEvents.length;
    const notifCount = testDbStore.notifications.length;
    const repeatApprove = await request(app)
      .post(`/tournaments/payments/${sub.body.data.submission.id}/review`)
      .set("Authorization", authHeader(UserRole.PROVINCIAL_DIRECTOR, USER_ORGANIZER))
      .send({ decision: "APPROVE" });
    expect(repeatApprove.status).toBe(200);
    expect(repeatApprove.body.data.idempotent).toBe(true);
    expect(testDbStore.auditEvents.length).toBe(auditCount);
    expect(testDbStore.notifications.length).toBe(notifCount);

    const rejectAfterApprove = await request(app)
      .post(`/tournaments/payments/${sub.body.data.submission.id}/review`)
      .set("Authorization", authHeader(UserRole.PROVINCIAL_DIRECTOR, USER_ORGANIZER))
      .send({ decision: "REJECT", rejectionReason: "Changed mind" });
    expect(rejectAfterApprove.status).toBe(409);

    const sub2 = await request(app)
      .post(`/tournaments/events/${EVENT_PAID_ORG_2}/payments/submit`)
      .set("Authorization", authHeader(UserRole.ATHLETE, USER_ATHLETE_B))
      .send({
        registrationId: REG_B,
        paymentMethod: "RAAST",
        transactionReference: "RAAST-REJECT-FIRST-01",
        receiptImageBase64: buildValidPngWithTextChunkBase64(),
        receiptMimeType: "image/png",
      });
    expect(sub2.status).toBe(201);

    const reject2 = await request(app)
      .post(`/tournaments/payments/${sub2.body.data.submission.id}/review`)
      .set("Authorization", authHeader(UserRole.PROVINCIAL_DIRECTOR, USER_ORGANIZER))
      .send({ decision: "REJECT", rejectionReason: "Amount mismatch on receipt." });
    expect(reject2.status).toBe(200);
    expect(
      testDbStore.notifications.some(
        (n) => n.userId === USER_ATHLETE_B && n.metadata?.type === "PAYMENT_REJECTED"
      )
    ).toBe(true);

    const approveAfterReject = await request(app)
      .post(`/tournaments/payments/${sub2.body.data.submission.id}/review`)
      .set("Authorization", authHeader(UserRole.PROVINCIAL_DIRECTOR, USER_ORGANIZER))
      .send({ decision: "APPROVE" });
    expect(approveAfterReject.status).toBe(409);
  });

  it("9. Paid division update preserves PENDING_PAYMENT (no fee bypass) and preserves VERIFIED/PENDING_VERIFICATION status", async () => {
    const updateUnpaid = await request(app)
      .post("/tournaments/registrations")
      .set("Authorization", authHeader(UserRole.ATHLETE, USER_ATHLETE_A))
      .send({
        eventId: EVENT_PAID_ORG,
        athleteId: PROFILE_ATHLETE_A,
        division: "SENIOR",
        weightClass: "95kg",
        arm: "LEFT",
        guestCount: 2,
        paymentMethod: "PKR_MANUAL",
        allowUpdate: true,
      });
    expect(updateUnpaid.status).toBe(201);
    expect(updateUnpaid.body.status).toBe("PENDING_PAYMENT");
    expect(updateUnpaid.body.weightClass).toBe("95kg");

    const sub = await request(app)
      .post(`/tournaments/events/${EVENT_PAID_ORG}/payments/submit`)
      .set("Authorization", authHeader(UserRole.ATHLETE, USER_ATHLETE_A))
      .send({
        registrationId: REG_A,
        paymentMethod: "EASYPAISA",
        transactionReference: "EP-KEEP-VERIFIED-77",
        receiptImageBase64: buildValidJpegWithExifBase64(),
        receiptMimeType: "image/jpeg",
      });
    expect(sub.status).toBe(201);

    await request(app)
      .post(`/tournaments/payments/${sub.body.data.submission.id}/review`)
      .set("Authorization", authHeader(UserRole.PROVINCIAL_DIRECTOR, USER_ORGANIZER))
      .send({ decision: "APPROVE" });

    const updateVerified = await request(app)
      .post("/tournaments/registrations")
      .set("Authorization", authHeader(UserRole.ATHLETE, USER_ATHLETE_A))
      .send({
        eventId: EVENT_PAID_ORG,
        athleteId: PROFILE_ATHLETE_A,
        division: "SENIOR",
        weightClass: "105kg",
        arm: "RIGHT",
        guestCount: 1,
        paymentMethod: "PKR_MANUAL",
        allowUpdate: true,
      });
    expect(updateVerified.status).toBe(201);
    expect(updateVerified.body.status).toBe("APPROVED");
    const regAfter = testDbStore.eventRegistrations.find((r) => r.id === REG_A);
    expect(regAfter?.paymentStatus).toBe("VERIFIED");
    expect(regAfter?.paymentConfirmedByOrganizer).toBe(true);
    expect(regAfter?.weightClass).toBe("105kg");
  });

  it("10. Enforces WO-02 Tier 1 + Tier 2 identity verification before manual PKR payment submission", async () => {
    // Strip Tier 2 verification for athlete A
    testDbStore.athleteVerifications = testDbStore.athleteVerifications.filter(
      (v) => v.athleteId !== USER_ATHLETE_A
    );
    const unverifiedRes = await request(app)
      .post(`/tournaments/events/${EVENT_PAID_ORG}/payments/submit`)
      .set("Authorization", authHeader(UserRole.ATHLETE, USER_ATHLETE_A))
      .send({
        registrationId: REG_A,
        paymentMethod: "CASH_AT_VENUE",
      });
    expect(unverifiedRes.status).toBe(403);
  });
});

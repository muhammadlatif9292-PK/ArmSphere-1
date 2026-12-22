import crypto from "crypto";
import { describe, it, expect, beforeEach, afterEach } from "vitest";
import request from "supertest";
import { testDbStore } from "./setup.js";
import { app } from "../app.js";
import { EmailDeliveryService } from "../services/emailDelivery.js";
import { AuthService } from "../services/auth.js";
import { DEFAULT_LAUNCH_CAMPAIGN_SLUG } from "../services/waitlist.js";
import { generateAccessToken } from "@armsphere/cryptography";
import { UserRole } from "@armsphere/types";
import env from "../config/env.js";

function sha256(value: string): string {
  return crypto.createHash("sha256").update(value).digest("hex");
}

describe("Launch Hub Phase A — Waitlist & Theme Entitlements API", () => {
  const campaignId = "90000000-0000-0000-0000-000000000001";
  const adminUserId = "90000000-0000-0000-0000-000000000010";
  const nationalDirId = "90000000-0000-0000-0000-000000000011";
  const athleteUserId = "90000000-0000-0000-0000-000000000020";
  const athlete2UserId = "90000000-0000-0000-0000-000000000021";

  let adminToken: string;
  let nationalDirToken: string;
  let athleteToken: string;
  let athlete2Token: string;

  beforeEach(() => {
    EmailDeliveryService.enableTestCapture();

    testDbStore.launchCampaigns.push({
      id: campaignId,
      slug: DEFAULT_LAUNCH_CAMPAIGN_SLUG,
      launchAtUtc: null, // Coming soon mode
      founderCap: 50,
      launchWindowDays: 30,
      enabled: true,
      nextPosition: 1,
      createdAt: new Date(),
      updatedAt: new Date(),
    });

    testDbStore.users.push(
      {
        id: adminUserId,
        email: "sysadmin@armsphere.test",
        username: "waitlist_admin",
        role: UserRole.SYSTEM_ADMIN,
        fullName: "System Admin",
        isActive: true,
      },
      {
        id: nationalDirId,
        email: "director@armsphere.test",
        username: "waitlist_director",
        role: UserRole.NATIONAL_DIRECTOR,
        fullName: "National Director",
        isActive: true,
      },
      {
        id: athleteUserId,
        email: "founder@armsphere.test",
        username: "founder_user",
        role: UserRole.ATHLETE,
        fullName: "Founder Puller",
        isActive: true,
      },
      {
        id: athlete2UserId,
        email: "wave@armsphere.test",
        username: "wave_user",
        role: UserRole.ATHLETE,
        fullName: "Wave Puller",
        isActive: true,
      }
    );

    adminToken = generateAccessToken(adminUserId, "sysadmin@armsphere.test", UserRole.SYSTEM_ADMIN, env.JWT_ACCESS_SECRET);
    nationalDirToken = generateAccessToken(
      nationalDirId,
      "director@armsphere.test",
      UserRole.NATIONAL_DIRECTOR,
      env.JWT_ACCESS_SECRET
    );
    athleteToken = generateAccessToken(athleteUserId, "founder@armsphere.test", UserRole.ATHLETE, env.JWT_ACCESS_SECRET);
    athlete2Token = generateAccessToken(athlete2UserId, "wave@armsphere.test", UserRole.ATHLETE, env.JWT_ACCESS_SECRET);
  });

  afterEach(() => {
    EmailDeliveryService.disableTestCapture();
  });

  async function joinAndVerify(email: string, extra?: Record<string, unknown>) {
    const joinRes = await request(app)
      .post("/waitlist")
      .send({
        email,
        displayName: extra?.displayName ?? "Puller",
        roleInterest: extra?.roleInterest ?? "ATHLETE",
        consentMarketing: true,
        ...extra,
      });
    expect(joinRes.status).toBe(202);

    const captured = EmailDeliveryService.getCapturedEmailsForTesting().waitlistVerifications;
    const latest = captured[captured.length - 1];
    expect(latest.to).toBe(email.trim().toLowerCase());

    const confirmRes = await request(app)
      .post("/waitlist/verify/confirm")
      .set("Accept", "application/json")
      .send({ token: latest.verifyToken });

    return { joinRes, confirmRes, token: latest.verifyToken };
  }

  describe("Fail-closed registration & email gate", () => {
    it("rejects public signups with 503 when campaign is disabled", async () => {
      testDbStore.launchCampaigns[0].enabled = false;

      const res = await request(app)
        .post("/waitlist")
        .send({ email: "closed@armsphere.test", consentMarketing: true });

      expect(res.status).toBe(503);
      expect(res.body.code).toBe("WAITLIST_DISABLED");
      expect(testDbStore.waitlistEntries).toHaveLength(0);
    });

    it("fails closed with 503 in production when no email provider key is configured", async () => {
      EmailDeliveryService.disableTestCapture();
      const origNodeEnv = env.NODE_ENV;
      const origResend = env.RESEND_API_KEY;
      const origSendgrid = env.SENDGRID_API_KEY;
      try {
        (env as any).NODE_ENV = "production";
        (env as any).RESEND_API_KEY = "";
        (env as any).SENDGRID_API_KEY = "";

        const res = await request(app)
          .post("/waitlist")
          .send({ email: "prodgate@armsphere.test", consentMarketing: true });

        expect(res.status).toBe(503);
        expect(res.body.code).toBe("EMAIL_PROVIDER_UNCONFIGURED");
        expect(testDbStore.waitlistEntries).toHaveLength(0);
      } finally {
        (env as any).NODE_ENV = origNodeEnv;
        (env as any).RESEND_API_KEY = origResend;
        (env as any).SENDGRID_API_KEY = origSendgrid;
      }
    });
  });

  describe("Join, deduplication, tamper-proofing & CSRF wiring", () => {
    it("normalizes and deduplicates case-variant emails without leaking existence or raw tokens", async () => {
      const first = await request(app)
        .post("/waitlist")
        .send({ email: "  Alice@Example.COM  ", displayName: "Alice", roleInterest: "ATHLETE", consentMarketing: true });

      expect(first.status).toBe(202);
      expect(first.body.data.status).toBe("verification_pending");
      expect(JSON.stringify(first.body)).not.toContain("token");
      expect(testDbStore.waitlistEntries).toHaveLength(1);
      expect(testDbStore.waitlistEntries[0].email).toBe("alice@example.com");

      const capturedToken = EmailDeliveryService.getCapturedEmailsForTesting().waitlistVerifications[0].verifyToken;
      expect(testDbStore.waitlistEntries[0].verificationTokenHash).toBe(sha256(capturedToken));
      expect(testDbStore.waitlistEntries[0].verificationTokenHash).not.toBe(capturedToken);

      // Duplicate case-variant email returns identical anti-enumeration response and does not create a second row.
      const dup = await request(app)
        .post("/waitlist")
        .send({ email: "alice@example.com", displayName: "Evil Overwrite", consentMarketing: false });

      expect(dup.status).toBe(202);
      expect(dup.body.data).toEqual(first.body.data);
      expect(testDbStore.waitlistEntries).toHaveLength(1);
      // Cooldown prevents re-sending email spam immediately
      expect(EmailDeliveryService.getCapturedEmailsForTesting().waitlistVerifications).toHaveLength(1);
    });

    it("ignores client-supplied privileged fields (tamper-proof)", async () => {
      await request(app)
        .post("/waitlist")
        .send({
          email: "tamper@armsphere.test",
          status: "verified",
          founder: true,
          founderNumber: 1,
          position: 1,
          themeId: "forged_mythic",
          source: "founder_50",
        });

      expect(testDbStore.waitlistEntries).toHaveLength(1);
      expect(testDbStore.waitlistEntries[0].status).toBe("pending_verification");
      expect(testDbStore.waitlistPositions).toHaveLength(0);
      expect(testDbStore.themeEntitlements).toHaveLength(0);
    });

    it("allows public POST /waitlist and POST /waitlist/verify/confirm through CSRF guard while keeping other routes protected", async () => {
      const csrf = { "x-test-force-csrf": "true" };
      const joinRes = await request(app)
        .post("/api/v1/waitlist")
        .set(csrf)
        .send({ email: "csrf@armsphere.test", consentMarketing: true });

      expect(joinRes.status).toBe(202);
      const token = EmailDeliveryService.getCapturedEmailsForTesting().waitlistVerifications[0].verifyToken;

      const confirmRes = await request(app)
        .post("/api/v1/waitlist/verify/confirm")
        .set(csrf)
        .set("Accept", "application/json")
        .send({ token });

      expect(confirmRes.status).toBe(200);
      expect(confirmRes.body.data.position).toBe(1);

      const protectedRes = await request(app)
        .post("/api/v1/payments/setup-intent")
        .set(csrf)
        .send({});
      expect(protectedRes.status).toBe(403);
      expect(protectedRes.body.error).toBe("CSRF Validation Failed");
    });

    it("unverified entries never consume a position or count as Founders", async () => {
      await request(app)
        .post("/waitlist")
        .send({ email: "unverified1@armsphere.test", consentMarketing: true });
      await request(app)
        .post("/waitlist")
        .send({ email: "unverified2@armsphere.test", consentMarketing: true });

      expect(testDbStore.waitlistEntries).toHaveLength(2);
      expect(testDbStore.waitlistPositions).toHaveLength(0);
      expect(testDbStore.launchCampaigns[0].nextPosition).toBe(1);

      const { confirmRes } = await joinAndVerify("verified1@armsphere.test");
      expect(confirmRes.status).toBe(200);
      expect(confirmRes.body.data.position).toBe(1);
      expect(confirmRes.body.data.founder).toBe(true);
      expect(confirmRes.body.data.founderNumber).toBe(1);
      expect(confirmRes.body.data.founderBadgeLabel).toBe("Founder #001");
    });
  });

  describe("Email-scanner safeguard (GET never consumes token)", () => {
    it("renders a no-inline-JS confirmation form on GET without mutating DB state", async () => {
      await request(app)
        .post("/waitlist")
        .send({ email: "scanner@armsphere.test", consentMarketing: true });

      const token = EmailDeliveryService.getCapturedEmailsForTesting().waitlistVerifications[0].verifyToken;

      // Simulate Outlook SafeLinks / Gmail prefetch hitting GET multiple times
      const get1 = await request(app).get(`/waitlist/verify?token=${token}`).set("Accept", "text/html");
      const get2 = await request(app).get(`/waitlist/verify?token=${token}`).set("Accept", "text/html");

      expect(get1.status).toBe(200);
      expect(get2.status).toBe(200);
      expect(get1.headers["cache-control"]).toBe("no-store");
      expect(get1.headers["referrer-policy"]).toBe("no-referrer");
      expect(get1.text).toContain("<form method=\"POST\" action=\"/waitlist/verify/confirm\">");
      expect(get1.text).not.toContain("<script");
      expect(testDbStore.waitlistEntries[0].status).toBe("pending_verification");
      expect(testDbStore.waitlistPositions).toHaveLength(0);

      // Now simulate user explicitly clicking the form submit button (application/x-www-form-urlencoded)
      const postConfirm = await request(app)
        .post("/waitlist/verify/confirm")
        .type("form")
        .set("Accept", "text/html")
        .send({ token });

      expect(postConfirm.status).toBe(200);
      expect(postConfirm.text).toContain("Founder #001");
      expect(testDbStore.waitlistEntries[0].status).toBe("verified");
      expect(testDbStore.waitlistEntries[0].verificationTokenHash).toBeNull();
      expect(testDbStore.waitlistPositions).toHaveLength(1);

      // Replaying the consumed token fails cleanly and does not assign a second position
      const replay = await request(app)
        .post("/waitlist/verify/confirm")
        .set("Accept", "application/json")
        .send({ token });

      expect(replay.status).toBe(400);
      expect(testDbStore.waitlistPositions).toHaveLength(1);
      expect(testDbStore.launchCampaigns[0].nextPosition).toBe(2);
    });

    it("rejects expired verification tokens without assigning a position", async () => {
      await request(app)
        .post("/waitlist")
        .send({ email: "expired@armsphere.test", consentMarketing: true });

      const token = EmailDeliveryService.getCapturedEmailsForTesting().waitlistVerifications[0].verifyToken;
      testDbStore.waitlistEntries[0].verificationExpiresAt = new Date(Date.now() - 1000);

      const getRes = await request(app).get(`/waitlist/verify?token=${token}`).set("Accept", "text/html");
      expect(getRes.status).toBe(410);

      const postRes = await request(app)
        .post("/waitlist/verify/confirm")
        .set("Accept", "application/json")
        .send({ token });
      expect(postRes.status).toBe(400);
      expect(testDbStore.waitlistPositions).toHaveLength(0);
    });
  });

  describe("Founder 50 cap boundary & launch cutoff", () => {
    it("assigns Founder #001-#050 strictly and places #051+ into Launch Wave without a Founder number", async () => {
      // Seed positions 1..49 via launchCampaigns nextPosition=49 and 48 existing records to keep test fast & verify exact 49/50/51 boundary.
      for (let i = 1; i <= 48; i++) {
        const entryId = `91000000-0000-0000-0000-${String(i).padStart(12, "0")}`;
        testDbStore.waitlistEntries.push({
          id: entryId,
          campaignId,
          email: `seed${i}@armsphere.test`,
          status: "verified",
          verificationTokenHash: null,
          consentMarketing: true,
          publicDisplayOptIn: false,
          createdAt: new Date(),
          updatedAt: new Date(),
        });
        testDbStore.waitlistPositions.push({
          id: `92000000-0000-0000-0000-${String(i).padStart(12, "0")}`,
          entryId,
          campaignId,
          position: i,
          founder: true,
          founderNumber: i,
          assignedAt: new Date(),
        });
      }
      testDbStore.launchCampaigns[0].nextPosition = 49;

      const v49 = await joinAndVerify("p49@armsphere.test");
      expect(v49.confirmRes.body.data).toMatchObject({
        position: 49,
        founder: true,
        founderNumber: 49,
        founderBadgeLabel: "Founder #049",
        cohort: "founder_50",
      });

      const v50 = await joinAndVerify("p50@armsphere.test");
      expect(v50.confirmRes.body.data).toMatchObject({
        position: 50,
        founder: true,
        founderNumber: 50,
        founderBadgeLabel: "Founder #050",
        cohort: "founder_50",
      });

      const v51 = await joinAndVerify("p51@armsphere.test");
      expect(v51.confirmRes.body.data).toMatchObject({
        position: 51,
        founder: false,
        founderNumber: null,
        founderBadgeLabel: null,
        cohort: "launch_wave",
      });

      const founders = testDbStore.waitlistPositions.filter((p) => p.founder);
      expect(founders).toHaveLength(50);
    });

    it("does not assign Founder status after launchAtUtc has passed even if under cap", async () => {
      testDbStore.launchCampaigns[0].launchAtUtc = new Date(Date.now() - 60_000);

      const postCutoff = await joinAndVerify("afterlaunch@armsphere.test");
      expect(postCutoff.confirmRes.status).toBe(200);
      expect(postCutoff.confirmRes.body.data).toMatchObject({
        position: 1,
        founder: false,
        founderNumber: null,
        cohort: "launch_wave",
        launchMode: "launch_wave_open",
      });
    });
  });

  describe("Authenticated claim flow, idempotency & theme entitlements", () => {
    it("resolves non-entitled accounts strictly to classic_arena", async () => {
      const res = await request(app)
        .get("/me/theme-entitlements")
        .set("Authorization", `Bearer ${athleteToken}`);

      expect(res.status).toBe(200);
      expect(res.body.data).toMatchObject({
        entitledThemes: ["classic_arena"],
        defaultTheme: "classic_arena",
        hasForgedMythic: false,
        cohort: "standard",
        founderNumber: null,
        founderBadgeLabel: null,
        entitlements: [],
        waitlist: null,
        campaign: {
          launchMode: "coming_soon",
          launchAtUtc: null,
          launchWindowDays: 30,
          registrationEnabled: true,
        },
      });
    });

    it("claims Founder #001 via one-time email claim token and is idempotent on replay", async () => {
      await joinAndVerify("founder@armsphere.test");

      // Request claim token (sent strictly to verified waitlist email)
      const reqClaim = await request(app)
        .post("/waitlist/claim/request")
        .set("Authorization", `Bearer ${athleteToken}`);
      expect(reqClaim.status).toBe(202);

      const claimEmails = EmailDeliveryService.getCapturedEmailsForTesting().waitlistClaims;
      expect(claimEmails).toHaveLength(1);
      const claimToken = claimEmails[0].claimToken;

      // Another account cannot hijack this claim token
      const hijack = await request(app)
        .post("/waitlist/claim")
        .set("Authorization", `Bearer ${athlete2Token}`)
        .send({ claimToken });
      expect(hijack.status).toBe(403);
      expect(testDbStore.themeEntitlements).toHaveLength(0);

      // Legitimate owner claims successfully
      const claim1 = await request(app)
        .post("/waitlist/claim")
        .set("Authorization", `Bearer ${athleteToken}`)
        .send({ claimToken });

      expect(claim1.status).toBe(200);
      expect(claim1.body.data).toMatchObject({
        claimed: true,
        alreadyClaimed: false,
        hasForgedMythic: true,
        entitledThemes: ["classic_arena", "forged_mythic"],
        defaultTheme: "classic_arena",
        cohort: "founder_50",
        founderNumber: 1,
        founderBadgeLabel: "Founder #001",
      });

      // Replaying the same claim token for the SAME user returns 200 idempotently
      const claim2 = await request(app)
        .post("/waitlist/claim")
        .set("Authorization", `Bearer ${athleteToken}`)
        .send({ claimToken });

      expect(claim2.status).toBe(200);
      expect(claim2.body.data.alreadyClaimed).toBe(true);
      expect(claim2.body.data.founderNumber).toBe(1);
      expect(testDbStore.waitlistClaims).toHaveLength(1);
      expect(testDbStore.themeEntitlements).toHaveLength(1);

      // Different user replaying already-used claim token gets 409 Conflict
      const replayOther = await request(app)
        .post("/waitlist/claim")
        .set("Authorization", `Bearer ${athlete2Token}`)
        .send({ claimToken });
      expect(replayOther.status).toBe(409);

      // GET /me/theme-entitlements reflects permanent Founder entitlement
      const meRes = await request(app)
        .get("/api/v1/me/theme-entitlements")
        .set("Authorization", `Bearer ${athleteToken}`);
      expect(meRes.status).toBe(200);
      expect(meRes.body.data.cohort).toBe("founder_50");
      expect(meRes.body.data.founderNumber).toBe(1);
      expect(meRes.body.data.waitlist.status).toBe("claimed");
    });

    it("gates Launch Wave claiming strictly to the 30-day post-launch window", async () => {
      testDbStore.launchCampaigns[0].founderCap = 1;
      await joinAndVerify("founder@armsphere.test"); // position 1 -> Founder #001
      await joinAndVerify("wave@armsphere.test"); // position 2 -> Launch Wave eligible

      const reqWave = await request(app)
        .post("/waitlist/claim/request")
        .set("Authorization", `Bearer ${athlete2Token}`);
      expect(reqWave.status).toBe(202);
      const waveClaimToken = EmailDeliveryService.getCapturedEmailsForTesting().waitlistClaims[0].claimToken;

      // Coming soon (launchAtUtc = NULL): Launch Wave claim blocked with 409 without burning token
      const preLaunchClaim = await request(app)
        .post("/waitlist/claim")
        .set("Authorization", `Bearer ${athlete2Token}`)
        .send({ claimToken: waveClaimToken });
      expect(preLaunchClaim.status).toBe(409);
      expect(testDbStore.waitlistClaims).toHaveLength(0);

      // Launch opened 10 days ago (inside 30-day window): succeeds
      testDbStore.launchCampaigns[0].launchAtUtc = new Date(Date.now() - 10 * 24 * 60 * 60 * 1000);
      const inWindowClaim = await request(app)
        .post("/waitlist/claim")
        .set("Authorization", `Bearer ${athlete2Token}`)
        .send({ claimToken: waveClaimToken });
      expect(inWindowClaim.status).toBe(200);
      expect(inWindowClaim.body.data).toMatchObject({
        claimed: true,
        alreadyClaimed: false,
        cohort: "launch_wave",
        hasForgedMythic: true,
        founderNumber: null,
        founderBadgeLabel: null,
      });

      // Past 30-day window: another Launch Wave verified entry is rejected with 409
      const thirdUserId = "90000000-0000-0000-0000-000000000022";
      testDbStore.users.push({
        id: thirdUserId,
        email: "late@armsphere.test",
        username: "late_user",
        role: UserRole.ATHLETE,
        fullName: "Late Puller",
        isActive: true,
      });
      const thirdToken = generateAccessToken(thirdUserId, "late@armsphere.test", UserRole.ATHLETE, env.JWT_ACCESS_SECRET);
      await joinAndVerify("late@armsphere.test");
      await request(app).post("/waitlist/claim/request").set("Authorization", `Bearer ${thirdToken}`);
      const lateClaimToken = EmailDeliveryService.getCapturedEmailsForTesting().waitlistClaims[1].claimToken;

      testDbStore.launchCampaigns[0].launchAtUtc = new Date(Date.now() - 31 * 24 * 60 * 60 * 1000);
      const expiredWindowClaim = await request(app)
        .post("/waitlist/claim")
        .set("Authorization", `Bearer ${thirdToken}`)
        .send({ claimToken: lateClaimToken });
      expect(expiredWindowClaim.status).toBe(409);
      expect(testDbStore.themeEntitlements.find((e) => e.userId === thirdUserId)).toBeUndefined();
    });

    it("rejects unauthenticated access to claim and entitlements endpoints", async () => {
      const meRes = await request(app).get("/me/theme-entitlements");
      expect(meRes.status).toBe(401);

      const claimReqRes = await request(app).post("/waitlist/claim/request");
      expect(claimReqRes.status).toBe(401);

      const claimRes = await request(app).post("/waitlist/claim").send({ claimToken: "a".repeat(64) });
      expect(claimRes.status).toBe(401);
    });
  });

  describe("Admin API RBAC, audit logging & manual grants", () => {
    it("enforces RBAC on admin waitlist routes and never exposes token hashes", async () => {
      await joinAndVerify("founder@armsphere.test");
      await request(app)
        .post("/waitlist")
        .send({ email: "pending@armsphere.test", consentMarketing: false });

      // Athletes denied
      const athleteSummary = await request(app)
        .get("/admin/waitlist/summary")
        .set("Authorization", `Bearer ${athleteToken}`);
      expect(athleteSummary.status).toBe(403);

      // National Director may read summary/list, but cannot mutate campaign or grant entitlements
      const dirSummary = await request(app)
        .get("/admin/waitlist/summary")
        .set("Authorization", `Bearer ${nationalDirToken}`);
      expect(dirSummary.status).toBe(200);
      expect(dirSummary.body.data.counts).toMatchObject({
        totalEntries: 2,
        pendingVerification: 1,
        verified: 1,
        foundersAssigned: 1,
        foundersRemaining: 49,
      });

      const dirPatch = await request(app)
        .patch("/admin/waitlist/campaign")
        .set("Authorization", `Bearer ${nationalDirToken}`)
        .send({ enabled: false, reason: "Unauthorized toggle" });
      expect(dirPatch.status).toBe(403);

      // Admin list excludes token hashes
      const listRes = await request(app)
        .get("/admin/waitlist/entries")
        .set("Authorization", `Bearer ${adminToken}`);
      expect(listRes.status).toBe(200);
      expect(listRes.body.data.total).toBe(2);
      const serialized = JSON.stringify(listRes.body);
      expect(serialized).not.toContain("verificationTokenHash");
      expect(serialized).not.toContain("claimTokenHash");
    });

    it("audits campaign updates, manual corrections, resends, and admin theme grants/revokes", async () => {
      await request(app)
        .post("/waitlist")
        .send({ email: "manual@armsphere.test", consentMarketing: true });
      const pendingEntry = testDbStore.waitlistEntries[0];

      // Resend verification
      const resendRes = await request(app)
        .post(`/admin/waitlist/entries/${pendingEntry.id}/resend`)
        .set("Authorization", `Bearer ${adminToken}`);
      expect(resendRes.status).toBe(200);
      expect(EmailDeliveryService.getCapturedEmailsForTesting().waitlistVerifications).toHaveLength(2);

      // Manual correction requires audit reason
      const badCorrect = await request(app)
        .patch(`/admin/waitlist/entries/${pendingEntry.id}`)
        .set("Authorization", `Bearer ${adminToken}`)
        .send({ status: "rejected", reason: "no" });
      expect(badCorrect.status).toBe(400);

      const goodCorrect = await request(app)
        .patch(`/admin/waitlist/entries/${pendingEntry.id}`)
        .set("Authorization", `Bearer ${adminToken}`)
        .send({ status: "rejected", reason: "Duplicate spam signup verified manually" });
      expect(goodCorrect.status).toBe(200);
      expect(goodCorrect.body.data.status).toBe("rejected");
      expect(testDbStore.waitlistEntries[0].verificationTokenHash).toBeNull();

      // Campaign update
      const campRes = await request(app)
        .patch("/admin/waitlist/campaign")
        .set("Authorization", `Bearer ${adminToken}`)
        .send({ enabled: false, launchAtUtc: "2027-01-15T12:00:00Z", reason: "Staging launch date rehearsal" });
      expect(campRes.status).toBe(200);
      expect(campRes.body.data.enabled).toBe(false);
      expect(campRes.body.data.launchMode).toBe("scheduled");

      // Admin manual grant for owner test account
      const grantRes = await request(app)
        .post("/admin/waitlist/entitlements/grant")
        .set("Authorization", `Bearer ${adminToken}`)
        .send({
          userId: athlete2UserId,
          themeId: "forged_mythic",
          reason: "Owner test account preview grant",
        });
      expect(grantRes.status).toBe(200);
      expect(grantRes.body.data.source).toBe("admin_grant");

      const meAfterGrant = await request(app)
        .get("/me/theme-entitlements")
        .set("Authorization", `Bearer ${athlete2Token}`);
      expect(meAfterGrant.body.data.hasForgedMythic).toBe(true);
      expect(meAfterGrant.body.data.cohort).toBe("admin_grant");

      // Admin revoke restores account cleanly to classic_arena
      const revokeRes = await request(app)
        .post("/admin/waitlist/entitlements/revoke")
        .set("Authorization", `Bearer ${adminToken}`)
        .send({
          userId: athlete2UserId,
          themeId: "forged_mythic",
          reason: "Revoking temporary test grant",
        });
      expect(revokeRes.status).toBe(200);

      const meAfterRevoke = await request(app)
        .get("/me/theme-entitlements")
        .set("Authorization", `Bearer ${athlete2Token}`);
      expect(meAfterRevoke.body.data.hasForgedMythic).toBe(false);
      expect(meAfterRevoke.body.data.entitledThemes).toEqual(["classic_arena"]);

      const actions = testDbStore.auditLogs.map((l) => l.action);
      expect(actions).toContain("WAITLIST_VERIFICATION_RESENT");
      expect(actions).toContain("WAITLIST_ENTRY_CORRECTED");
      expect(actions).toContain("WAITLIST_CAMPAIGN_UPDATED");
      expect(actions).toContain("THEME_ENTITLEMENT_ADMIN_GRANTED");
      expect(actions).toContain("THEME_ENTITLEMENT_ADMIN_REVOKED");
    });

    it("unconditionally grants forged_mythic to SYSTEM_ADMIN accounts", async () => {
      const adminEntRes = await request(app)
        .get("/me/theme-entitlements")
        .set("Authorization", `Bearer ${adminToken}`);
      expect(adminEntRes.status).toBe(200);
      expect(adminEntRes.body.data.hasForgedMythic).toBe(true);
      expect(adminEntRes.body.data.entitledThemes).toEqual([
        "classic_arena",
        "forged_mythic",
      ]);
      expect(adminEntRes.body.data.cohort).toBe("admin_grant");
    });

    it("upgrades an existing admin_grant to founder_50 on claim and refuses admin overwrite of active founder_50", async () => {
      // Owner initially granted test access via admin_grant
      const grantRes = await request(app)
        .post("/admin/waitlist/entitlements/grant")
        .set("Authorization", `Bearer ${adminToken}`)
        .send({
          userId: athleteUserId,
          themeId: "forged_mythic",
          reason: "Pre-launch owner test grant",
        });
      expect(grantRes.status).toBe(200);

      // User verifies waitlist #1 and claims Founder #001
      await joinAndVerify("founder@armsphere.test");
      await request(app).post("/waitlist/claim/request").set("Authorization", `Bearer ${athleteToken}`);
      const claimToken = EmailDeliveryService.getCapturedEmailsForTesting().waitlistClaims[0].claimToken;

      const claimRes = await request(app)
        .post("/waitlist/claim")
        .set("Authorization", `Bearer ${athleteToken}`)
        .send({ claimToken });
      expect(claimRes.status).toBe(200);
      expect(claimRes.body.data).toMatchObject({
        cohort: "founder_50",
        founderNumber: 1,
        founderBadgeLabel: "Founder #001",
      });

      // Admin grant refuses to downgrade active founder_50
      const overwriteAttempt = await request(app)
        .post("/admin/waitlist/entitlements/grant")
        .set("Authorization", `Bearer ${adminToken}`)
        .send({
          userId: athleteUserId,
          themeId: "forged_mythic",
          reason: "Should fail without touching founder",
        });
      expect(overwriteAttempt.status).toBe(409);

      // Admin revoke blocks revoking founder_50 without confirmFounderRevoke=true
      const revokeBlocked = await request(app)
        .post("/admin/waitlist/entitlements/revoke")
        .set("Authorization", `Bearer ${adminToken}`)
        .send({
          userId: athleteUserId,
          themeId: "forged_mythic",
          reason: "Accidental click safeguard test",
        });
      expect(revokeBlocked.status).toBe(409);
    });

    it("preserves rejectedReason on display-name edits and respects consent confirmation checkboxes", async () => {
      await request(app)
        .post("/waitlist")
        .send({
          email: "consentcheck@armsphere.test",
          displayName: "Initial",
          consentMarketing: true,
          publicDisplayOptIn: true,
        });
      const token = EmailDeliveryService.getCapturedEmailsForTesting().waitlistVerifications[0].verifyToken;

      const htmlGet = await request(app).get(`/waitlist/verify?token=${token}`).set("Accept", "text/html");
      expect(htmlGet.status).toBe(200);
      expect(htmlGet.text).toContain("name=\"consentMarketing\"");
      expect(htmlGet.text).toContain("name=\"publicDisplayOptIn\"");

      // Email owner unchecks both consents on confirmation POST
      const htmlPost = await request(app)
        .post("/waitlist/verify/confirm")
        .type("form")
        .set("Accept", "text/html")
        .send({ token, consentSubmitted: "1" });
      expect(htmlPost.status).toBe(200);
      expect(testDbStore.waitlistEntries[0].consentMarketing).toBe(false);
      expect(testDbStore.waitlistEntries[0].publicDisplayOptIn).toBe(false);

      // Admin rejects, then edits displayName — original rejection reason must be preserved
      const entryId = testDbStore.waitlistEntries[0].id;
      await request(app)
        .patch(`/admin/waitlist/entries/${entryId}`)
        .set("Authorization", `Bearer ${adminToken}`)
        .send({ status: "rejected", reason: "Original spam rejection reason" });

      const editNameRes = await request(app)
        .patch(`/admin/waitlist/entries/${entryId}`)
        .set("Authorization", `Bearer ${adminToken}`)
        .send({ displayName: "Updated Name", reason: "Fixing typo in display name" });
      expect(editNameRes.status).toBe(200);
      expect(editNameRes.body.data.rejectedReason).toBe("Original spam rejection reason");
      expect(editNameRes.body.data.displayName).toBe("Updated Name");
    });

    it("returns standard cohort for post-launch verifications and grants Launch Wave on new registrations in window", async () => {
      // Day 45 after launch (window closed)
      testDbStore.launchCampaigns[0].launchAtUtc = new Date(Date.now() - 45 * 24 * 60 * 60 * 1000);
      testDbStore.launchCampaigns[0].launchWindowDays = 30;
      const late = await joinAndVerify("postwindow@armsphere.test");
      expect(late.confirmRes.body.data.cohort).toBe("standard");
      expect(late.confirmRes.body.data.founder).toBe(false);

      // Inside 30-day Launch Wave window: new account signup automatically receives launch_wave
      testDbStore.launchCampaigns[0].launchAtUtc = new Date(Date.now() - 5 * 24 * 60 * 60 * 1000);
      const newUser = await AuthService.register({
        email: "directwave@armsphere.test",
        username: "direct_wave_user",
        passwordPlain: "StrongPass123!",
        fullName: "Direct Wave User",
      });
      const entRes = await request(app)
        .get("/me/theme-entitlements")
        .set(
          "Authorization",
          `Bearer ${generateAccessToken(newUser.id, newUser.email, UserRole.ATHLETE, env.JWT_ACCESS_SECRET)}`
        );
      expect(entRes.status).toBe(200);
      expect(entRes.body.data.cohort).toBe("launch_wave");
      expect(entRes.body.data.hasForgedMythic).toBe(true);
    });

    it("anonymizes waitlist PII and unlinks claim on account deletion", async () => {
      await joinAndVerify("founder@armsphere.test");
      await request(app).post("/waitlist/claim/request").set("Authorization", `Bearer ${athleteToken}`);
      const claimToken = EmailDeliveryService.getCapturedEmailsForTesting().waitlistClaims[0].claimToken;
      const claimRes = await request(app)
        .post("/waitlist/claim")
        .set("Authorization", `Bearer ${athleteToken}`)
        .send({ claimToken });
      expect(claimRes.status).toBe(200);

      await AuthService.deleteAccount(athleteUserId);

      const listRes = await request(app)
        .get("/admin/waitlist/entries")
        .set("Authorization", `Bearer ${adminToken}`);
      expect(listRes.status).toBe(200);
      const entry = listRes.body.data.items[0];
      expect(entry.email).toContain("@deleted.armsphere.invalid");
      expect(entry.displayName).toBeNull();
      expect(entry.claimedByUserId).toBeNull();
      expect(testDbStore.waitlistClaims).toHaveLength(0);
    });
  });
});

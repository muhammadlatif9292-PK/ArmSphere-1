import { describe, it, expect, beforeEach } from "vitest";
import request from "supertest";
import { testDbStore } from "./setup.js";
import { app } from "../app.js";
import { EmailDeliveryService } from "../services/emailDelivery.js";
import {
  DEFAULT_LAUNCH_CAMPAIGN_SLUG,
  WaitlistService,
} from "../services/waitlist.js";
import { generateAccessToken } from "@armsphere/cryptography";
import { UserRole } from "@armsphere/types";
import env from "../config/env.js";

describe("ArmSphere — Simplified Pre-Launch Interest & Early-Launch Theme Entitlements", () => {
  const campaignId = "90000000-0000-0000-0000-000000000001";
  const adminUserId = "90000000-0000-0000-0000-000000000010";
  const nationalDirId = "90000000-0000-0000-0000-000000000011";
  const athleteUserId = "90000000-0000-0000-0000-000000000020";

  let adminToken: string;
  let nationalDirToken: string;
  let athleteToken: string;

  beforeEach(() => {
    EmailDeliveryService.enableTestCapture();

    testDbStore.launchCampaigns.push({
      id: campaignId,
      slug: DEFAULT_LAUNCH_CAMPAIGN_SLUG,
      launchAtUtc: null,
      founderCap: 50,
      launchWindowDays: 30,
      enabled: false,
      nextPosition: 1,
      createdAt: new Date(),
      updatedAt: new Date(),
    });

    testDbStore.users.push(
      {
        id: adminUserId,
        email: "sysadmin@armsphere.test",
        username: "interest_admin",
        role: UserRole.SYSTEM_ADMIN,
        fullName: "System Admin",
        isActive: true,
      },
      {
        id: nationalDirId,
        email: "director@armsphere.test",
        username: "interest_director",
        role: UserRole.NATIONAL_DIRECTOR,
        fullName: "National Director",
        isActive: true,
      },
      {
        id: athleteUserId,
        email: "athlete@armsphere.test",
        username: "interest_athlete",
        role: UserRole.ATHLETE,
        fullName: "Regular Athlete",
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
    athleteToken = generateAccessToken(athleteUserId, "athlete@armsphere.test", UserRole.ATHLETE, env.JWT_ACCESS_SECRET);
  });

  describe("Public interest submission (POST /api/v1/launch-interest)", () => {
    it("accepts a single email without Resend, verification emails, or account creation", async () => {
      EmailDeliveryService.disableTestCapture();
      const origResend = env.RESEND_API_KEY;
      const origSendgrid = env.SENDGRID_API_KEY;
      const origEnv = env.NODE_ENV;
      try {
        (env as any).NODE_ENV = "production";
        (env as any).RESEND_API_KEY = "";
        (env as any).SENDGRID_API_KEY = "";

        const usersBefore = testDbStore.users.length;
        const res = await request(app)
          .post("/api/v1/launch-interest")
          .send({ email: "  Puller@Example.COM  " });

        expect(res.status).toBe(202);
        expect(res.body.success).toBe(true);
        expect(res.body.data.status).toBe("recorded");
        expect(res.body.data.message).toContain("ArmSphere interest list");
        expect(JSON.stringify(res.body)).not.toContain("puller@example.com");
        expect(testDbStore.launchInterestSubmissions).toHaveLength(1);
        expect(testDbStore.launchInterestSubmissions[0].email).toBe("puller@example.com");
        expect(testDbStore.users).toHaveLength(usersBefore);
        expect(testDbStore.themeEntitlements).toHaveLength(0);
      } finally {
        (env as any).NODE_ENV = origEnv;
        (env as any).RESEND_API_KEY = origResend;
        (env as any).SENDGRID_API_KEY = origSendgrid;
        EmailDeliveryService.enableTestCapture();
      }
    });

    it("deduplicates normalized case-variant emails and returns identical generic response", async () => {
      const first = await request(app)
        .post("/api/v1/launch-interest")
        .send({ email: "Alice@Example.COM" });
      const second = await request(app)
        .post("/api/v1/launch-interest")
        .send({ email: "  alice@example.com  " });

      expect(first.status).toBe(202);
      expect(second.status).toBe(202);
      expect(second.body.data).toEqual(first.body.data);
      expect(testDbStore.launchInterestSubmissions).toHaveLength(1);
      expect(EmailDeliveryService.getCapturedEmailsForTesting().waitlistVerifications).toHaveLength(0);
    });

    it("rejects malformed email addresses with HTTP 400", async () => {
      const res = await request(app)
        .post("/api/v1/launch-interest")
        .send({ email: "not-an-email" });

      expect(res.status).toBe(400);
      expect(testDbStore.launchInterestSubmissions).toHaveLength(0);
    });

    it("silently drops honeypot submissions without increasing the count", async () => {
      const res = await request(app)
        .post("/api/v1/launch-interest")
        .send({ email: "bot@spam.example", website: "https://spam.example" });

      expect(res.status).toBe(202);
      expect(res.body.data.status).toBe("recorded");
      expect(testDbStore.launchInterestSubmissions).toHaveLength(0);
    });

    it("passes CSRF guard on public POST /api/v1/launch-interest while keeping other routes protected", async () => {
      const csrf = { "x-test-force-csrf": "true" };
      const interestRes = await request(app)
        .post("/api/v1/launch-interest")
        .set(csrf)
        .send({ email: "csrf-ok@armsphere.test" });
      expect(interestRes.status).toBe(202);

      const protectedRes = await request(app)
        .post("/api/v1/payments/setup-intent")
        .set(csrf)
        .send({});
      expect(protectedRes.status).toBe(403);
    });

    it("ignores client-supplied entitlement or role fields", async () => {
      const res = await request(app)
        .post("/api/v1/launch-interest")
        .send({
          email: "tamper@armsphere.test",
          themeId: "forged_mythic",
          founder: true,
          role: "SYSTEM_ADMIN",
        });

      expect(res.status).toBe(202);
      expect(testDbStore.launchInterestSubmissions).toHaveLength(1);
      expect(testDbStore.themeEntitlements).toHaveLength(0);
    });

    it("retires legacy public /waitlist verification and claim routes with 410 Gone", async () => {
      const joinRes = await request(app).post("/api/v1/waitlist").send({ email: "old@armsphere.test" });
      expect(joinRes.status).toBe(410);
      expect(joinRes.body.code).toBe("WAITLIST_FLOW_DEPRECATED");

      const verifyRes = await request(app)
        .get("/api/v1/waitlist/verify?token=abc")
        .set("Accept", "application/json");
      expect(verifyRes.status).toBe(410);

      const claimRes = await request(app)
        .post("/api/v1/waitlist/claim")
        .set("Authorization", `Bearer ${athleteToken}`)
        .send({ claimToken: "abc" });
      expect(claimRes.status).toBe(410);
    });
  });

  describe("Public aggregate counter (GET /api/v1/launch-interest/count)", () => {
    it("rounds down in increments of 5, hides exact counts below 5, caches 15m, and leaks zero PII", async () => {
      const empty = await request(app).get("/api/v1/launch-interest/count");
      expect(empty.status).toBe(200);
      expect(empty.headers["cache-control"]).toContain("max-age=900");
      expect(empty.body).toEqual({
        success: true,
        data: { count: 0, approximate: true, threshold: 5 },
      });

      // Add 3 unique + 1 case-variant duplicate -> exact = 3 (< 5, bucket remains 0)
      await request(app).post("/api/v1/launch-interest").send({ email: "one@armsphere.test" });
      await request(app).post("/api/v1/launch-interest").send({ email: "ONE@armsphere.test" });
      await request(app).post("/api/v1/launch-interest").send({ email: "two@armsphere.test" });
      await request(app).post("/api/v1/launch-interest").send({ email: "three@armsphere.test" });

      const underFive = await request(app).get("/api/v1/launch-interest/count");
      expect(underFive.status).toBe(200);
      expect(underFive.body).toEqual({
        success: true,
        data: { count: 0, approximate: true, threshold: 5 },
      });
      expect(Object.keys(underFive.body.data).sort()).toEqual(["approximate", "count", "threshold"]);
      expect(JSON.stringify(underFive.body)).not.toContain("@");

      // Add 2 more (exact = 5) -> bucket jumps to 5
      await request(app).post("/api/v1/launch-interest").send({ email: "four@armsphere.test" });
      await request(app).post("/api/v1/launch-interest").send({ email: "five@armsphere.test" });
      const atFive = await request(app).get("/api/v1/launch-interest/count");
      expect(atFive.body.data).toEqual({ count: 5, approximate: true, threshold: 5 });

      // Add 2 more (exact = 7) -> bucket stays 5 (never exposes exact 7 publicly)
      await request(app).post("/api/v1/launch-interest").send({ email: "six@armsphere.test" });
      await request(app).post("/api/v1/launch-interest").send({ email: "seven@armsphere.test" });
      const atSeven = await request(app).get("/api/v1/launch-interest/count");
      expect(atSeven.body.data).toEqual({ count: 5, approximate: true, threshold: 5 });
    });
  });

  describe("Owner/admin privacy boundaries", () => {
    beforeEach(async () => {
      await request(app).post("/api/v1/launch-interest").send({ email: "alpha@armsphere.test" });
      // Seed a raw formula-prefixed row directly to verify CSV neutralization even for imported/legacy data.
      testDbStore.launchInterestSubmissions.push({
        id: "90000000-0000-0000-0000-000000000099",
        email: "=cmd|calc@evil.test",
        createdAt: new Date("2026-12-25T00:00:00.000Z"),
      });
    });

    it("rejects unauthenticated and non-admin access to submission list and CSV export", async () => {
      expect((await request(app).get("/api/v1/admin/launch-interest")).status).toBe(401);
      expect(
        (await request(app).get("/api/v1/admin/launch-interest").set("Authorization", `Bearer ${athleteToken}`)).status
      ).toBe(403);
      expect(
        (await request(app).get("/api/v1/admin/launch-interest/export").set("Authorization", `Bearer ${athleteToken}`)).status
      ).toBe(403);
      expect(
        (await request(app).get("/api/v1/admin/launch-interest").set("Authorization", `Bearer ${nationalDirToken}`)).status
      ).toBe(403);
      expect(
        (await request(app).get("/api/v1/admin/launch-interest/export").set("Authorization", `Bearer ${nationalDirToken}`)).status
      ).toBe(403);
    });

    it("allows owner (SYSTEM_ADMIN) to view submissions and export formula-safe CSV", async () => {
      const listRes = await request(app)
        .get("/api/v1/admin/launch-interest?search=alpha")
        .set("Authorization", `Bearer ${adminToken}`);
      expect(listRes.status).toBe(200);
      expect(listRes.body.data.total).toBe(1);
      expect(listRes.body.data.items[0].email).toBe("alpha@armsphere.test");

      const csvRes = await request(app)
        .get("/api/v1/admin/launch-interest/export")
        .set("Authorization", `Bearer ${adminToken}`);
      expect(csvRes.status).toBe(200);
      expect(csvRes.headers["content-type"]).toContain("text/csv");
      expect(csvRes.text).toContain("email,submitted_at_utc");
      expect(csvRes.text).toContain('"alpha@armsphere.test"');
      // Formula-injection guard prefixes leading "=" with single quote.
      expect(csvRes.text).toContain('"\'=cmd|calc@evil.test"');
    });

    it("supports (created_at, id) keyset cursor pagination beyond 200 rows, handles mid-browse signups, and breaks timestamp ties by id DESC", async () => {
      const baseTime = new Date("2026-12-01T00:00:00.000Z").getTime();
      for (let i = 0; i < 205; i++) {
        testDbStore.launchInterestSubmissions.push({
          id: `91000000-0000-0000-0000-${String(i).padStart(12, "0")}`,
          email: `paged_${String(i).padStart(3, "0")}@armsphere.test`,
          createdAt: new Date(baseTime + i * 1000),
        });
      }
      // Total = 205 seeded + 2 from beforeEach = 207
      const page1 = await request(app)
        .get("/api/v1/admin/launch-interest?limit=200")
        .set("Authorization", `Bearer ${adminToken}`);
      expect(page1.status).toBe(200);
      expect(page1.body.data.total).toBe(207);
      expect(page1.body.data.items).toHaveLength(200);
      expect(page1.body.data.hasMore).toBe(true);
      expect(typeof page1.body.data.nextCursor).toBe("string");

      // Simulate a brand-new signup arriving between page 1 and page 2!
      const arrivalEmail = "midbrowse_new@armsphere.test";
      testDbStore.launchInterestSubmissions.push({
        id: "92000000-0000-0000-0000-000000000001",
        email: arrivalEmail,
        createdAt: new Date("2026-12-30T00:00:00.000Z"),
      });

      const page2 = await request(app)
        .get(`/api/v1/admin/launch-interest?limit=200&cursor=${encodeURIComponent(page1.body.data.nextCursor)}`)
        .set("Authorization", `Bearer ${adminToken}`);
      expect(page2.status).toBe(200);
      expect(page2.body.data.total).toBe(208); // exact total includes new signup
      expect(page2.body.data.items).toHaveLength(7); // exact remaining older rows, NO duplicate shift!
      expect(page2.body.data.hasMore).toBe(false);
      expect(page2.body.data.nextCursor).toBeNull();

      const ids1 = new Set(page1.body.data.items.map((r: any) => r.id));
      for (const row of page2.body.data.items) {
        expect(ids1.has(row.id)).toBe(false);
        expect(row.email).not.toBe(arrivalEmail);
      }

      // Fresh refresh (no cursor) includes the new signup at the top
      const refreshed = await request(app)
        .get("/api/v1/admin/launch-interest?limit=5")
        .set("Authorization", `Bearer ${adminToken}`);
      expect(refreshed.body.data.items[0].email).toBe(arrivalEmail);

      // Equal created_at values break ties deterministically by id DESC across cursor boundary
      const tieTime = new Date("2027-01-01T00:00:00.000Z");
      testDbStore.launchInterestSubmissions.push(
        { id: "93000000-0000-0000-0000-000000000001", email: "tie_1@armsphere.test", createdAt: tieTime },
        { id: "93000000-0000-0000-0000-000000000002", email: "tie_2@armsphere.test", createdAt: tieTime },
        { id: "93000000-0000-0000-0000-000000000003", email: "tie_3@armsphere.test", createdAt: tieTime }
      );
      const tie1 = await request(app)
        .get("/api/v1/admin/launch-interest?search=tie_&limit=2")
        .set("Authorization", `Bearer ${adminToken}`);
      expect(tie1.body.data.items.map((r: any) => r.email)).toEqual([
        "tie_3@armsphere.test",
        "tie_2@armsphere.test",
      ]);
      expect(tie1.body.data.hasMore).toBe(true);

      const tie2 = await request(app)
        .get(`/api/v1/admin/launch-interest?search=tie_&limit=2&cursor=${encodeURIComponent(tie1.body.data.nextCursor)}`)
        .set("Authorization", `Bearer ${adminToken}`);
      expect(tie2.body.data.items.map((r: any) => r.email)).toEqual(["tie_1@armsphere.test"]);
      expect(tie2.body.data.hasMore).toBe(false);
      expect(tie2.body.data.nextCursor).toBeNull();

      // Malformed cursor returns clean HTTP 400
      const badCursor = await request(app)
        .get("/api/v1/admin/launch-interest?cursor=not-a-valid-cursor")
        .set("Authorization", `Bearer ${adminToken}`);
      expect(badCursor.status).toBe(400);

      // Filtered query counts only matching rows
      const filtered = await request(app)
        .get("/api/v1/admin/launch-interest?search=paged_00&limit=5")
        .set("Authorization", `Bearer ${adminToken}`);
      expect(filtered.status).toBe(200);
      expect(filtered.body.data.total).toBe(10); // paged_000..paged_009
      expect(filtered.body.data.items).toHaveLength(5);
      expect(filtered.body.data.hasMore).toBe(true);
    });
  });

  describe("Early-launch Forged Mythic entitlement rules (no cap)", () => {
    const LAUNCH_START = new Date("2027-02-01T00:00:00.000Z");
    const THIRTY_DAYS_MS = 30 * 24 * 60 * 60 * 1000;

    it("does NOT grant when launch_at_utc is NULL or campaign is disabled", async () => {
      testDbStore.launchCampaigns[0].enabled = true;
      testDbStore.launchCampaigns[0].launchAtUtc = null;
      expect(await WaitlistService.grantLaunchWaveForNewUserIfEligible(athleteUserId, LAUNCH_START)).toBe(false);

      testDbStore.launchCampaigns[0].enabled = false;
      testDbStore.launchCampaigns[0].launchAtUtc = LAUNCH_START;
      expect(await WaitlistService.grantLaunchWaveForNewUserIfEligible(athleteUserId, LAUNCH_START)).toBe(false);

      expect(testDbStore.themeEntitlements).toHaveLength(0);
    });

    it("enforces strict half-open window [launch_at_utc, launch_at_utc + launch_window_days)", async () => {
      testDbStore.launchCampaigns[0].enabled = true;
      testDbStore.launchCampaigns[0].launchAtUtc = LAUNCH_START;
      testDbStore.launchCampaigns[0].launchWindowDays = 30;

      // 1ms before launch -> NO
      expect(
        await WaitlistService.grantLaunchWaveForNewUserIfEligible(athleteUserId, new Date(LAUNCH_START.getTime() - 1))
      ).toBe(false);

      // Exact launch start -> YES
      expect(
        await WaitlistService.grantLaunchWaveForNewUserIfEligible(athleteUserId, LAUNCH_START)
      ).toBe(true);

      // Idempotent retry -> returns false, still single row
      expect(
        await WaitlistService.grantLaunchWaveForNewUserIfEligible(athleteUserId, LAUNCH_START)
      ).toBe(false);
      expect(testDbStore.themeEntitlements).toHaveLength(1);

      // 1ms before window end -> YES
      const u2 = "90000000-0000-0000-0000-000000000022";
      expect(
        await WaitlistService.grantLaunchWaveForNewUserIfEligible(
          u2,
          new Date(LAUNCH_START.getTime() + THIRTY_DAYS_MS - 1)
        )
      ).toBe(true);

      // Exact window end -> NO (strict <)
      const u3 = "90000000-0000-0000-0000-000000000023";
      expect(
        await WaitlistService.grantLaunchWaveForNewUserIfEligible(
          u3,
          new Date(LAUNCH_START.getTime() + THIRTY_DAYS_MS)
        )
      ).toBe(false);

      const summary = await WaitlistService.getThemeEntitlements(athleteUserId);
      expect(summary.hasForgedMythic).toBe(true);
      expect(summary.entitledThemes).toEqual(["classic_arena", "forged_mythic"]);
      expect(summary.founderNumber).toBeNull();
    });

    it("has NO numerical cap (60+ qualifying accounts all receive Forged Mythic without Hub signup)", async () => {
      testDbStore.launchCampaigns[0].enabled = true;
      testDbStore.launchCampaigns[0].launchAtUtc = LAUNCH_START;
      testDbStore.launchCampaigns[0].launchWindowDays = 30;
      testDbStore.launchCampaigns[0].founderCap = 1; // legacy column ignored!

      for (let i = 0; i < 65; i++) {
        const uid = `90000000-0000-0000-0000-${String(1000 + i).padStart(12, "0")}`;
        const granted = await WaitlistService.grantLaunchWaveForNewUserIfEligible(
          uid,
          new Date(LAUNCH_START.getTime() + 60_000 * i)
        );
        expect(granted).toBe(true);
      }
      expect(testDbStore.themeEntitlements).toHaveLength(65);
    });

    it("respects owner-configured launch_window_days (e.g., 7 days)", async () => {
      testDbStore.launchCampaigns[0].enabled = true;
      testDbStore.launchCampaigns[0].launchAtUtc = LAUNCH_START;
      testDbStore.launchCampaigns[0].launchWindowDays = 7;

      const day6 = new Date(LAUNCH_START.getTime() + 6 * 24 * 60 * 60 * 1000);
      const day7 = new Date(LAUNCH_START.getTime() + 7 * 24 * 60 * 60 * 1000);

      expect(await WaitlistService.grantLaunchWaveForNewUserIfEligible("90000000-0000-0000-0000-000000000031", day6)).toBe(true);
      expect(await WaitlistService.grantLaunchWaveForNewUserIfEligible("90000000-0000-0000-0000-000000000032", day7)).toBe(false);
    });

    it("Hub interest submission alone never grants Forged Mythic", async () => {
      await request(app).post("/api/v1/launch-interest").send({ email: "athlete@armsphere.test" });

      const res = await request(app)
        .get("/api/v1/me/theme-entitlements")
        .set("Authorization", `Bearer ${athleteToken}`);
      expect(res.status).toBe(200);
      expect(res.body.data.hasForgedMythic).toBe(false);
      expect(res.body.data.entitledThemes).toEqual(["classic_arena"]);
    });

    it("preserves owner admin_grant and revoke workflow", async () => {
      const grantRes = await request(app)
        .post("/api/v1/admin/waitlist/entitlements/grant")
        .set("Authorization", `Bearer ${adminToken}`)
        .send({ userId: athleteUserId, themeId: "forged_mythic", reason: "Owner QA testing" });
      expect(grantRes.status).toBe(200);

      const granted = await request(app)
        .get("/api/v1/me/theme-entitlements")
        .set("Authorization", `Bearer ${athleteToken}`);
      expect(granted.body.data.hasForgedMythic).toBe(true);
      expect(granted.body.data.cohort).toBe("admin_grant");

      const revokeRes = await request(app)
        .post("/api/v1/admin/waitlist/entitlements/revoke")
        .set("Authorization", `Bearer ${adminToken}`)
        .send({ userId: athleteUserId, themeId: "forged_mythic", reason: "End QA testing" });
      expect(revokeRes.status).toBe(200);

      const revoked = await request(app)
        .get("/api/v1/me/theme-entitlements")
        .set("Authorization", `Bearer ${athleteToken}`);
      expect(revoked.body.data.hasForgedMythic).toBe(false);
    });
  });
});

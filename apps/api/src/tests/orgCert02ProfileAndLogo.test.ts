import { describe, it, expect, beforeEach, vi } from "vitest";
import request from "supertest";
import { testDbStore } from "./setup.js";
import { app } from "../app.js";
import { UserRole } from "@armsphere/types";
import { generateAccessToken } from "@armsphere/cryptography";
import { hashPassword } from "@armsphere/cryptography";
import env from "../config/env.js";
import { StorageService } from "../services/storage.js";
import { db } from "../config/db.js";

// Valid minimal PNG header + IHDR + IEND bytes
const VALID_PNG_BYTES = Buffer.from(
  "89504e470d0a1a0a0000000d4948445200000001000000010802000000907753de0000000c4944415408d763f8ffff3f0005fe02fea7d6522e0000000049454e44ae426082",
  "hex"
);

// Valid minimal WebP magic bytes (RIFF....WEBP)
const VALID_WEBP_BYTES = Buffer.concat([
  Buffer.from("RIFF", "ascii"),
  Buffer.from([0x18, 0x00, 0x00, 0x00]),
  Buffer.from("WEBP", "ascii"),
  Buffer.from("VP8 ", "ascii"),
  Buffer.alloc(16, 0),
]);

describe("ORG-CERT-02 — Organization Onboarding, Logo Upload & Profile Security Suite", () => {
  const orgAId = "aaaaaaaa-1111-4444-8888-aaaaaaaaaaaa";
  const orgBId = "bbbbbbbb-2222-4444-8888-bbbbbbbbbbbb";
  const adminUserId = "55555555-5555-4444-8888-555555555555";
  const athleteUserId = "11111111-1111-4444-8888-111111111111";

  let orgAToken: string;
  let orgBToken: string;
  let adminToken: string;
  let athleteToken: string;

  beforeEach(async () => {
    vi.restoreAllMocks();
    testDbStore.users = [];
    testDbStore.organizations = [];
    testDbStore.events = [];
    testDbStore.auditLogs = [];
    if (Array.isArray((testDbStore as any).userRoleGrants)) {
      (testDbStore as any).userRoleGrants = [];
    }

    const codeHash = await hashPassword("ORG-2026-TEST");

    testDbStore.organizations.push(
      {
        id: orgAId,
        name: "Pakistan Armwrestling League",
        slug: "pakistan-armwrestling-league",
        accessCodeHash: codeHash,
        province: "Punjab",
        city: "",
        country: "PK",
        sanctioningBody: "ArmSphere Verified",
        status: "APPROVED",
        isOnboarded: false,
        onboardingCompletedAt: null,
        logoUrl: null,
        abbreviation: null,
        bio: null,
        socialHandle: null,
        createdAt: new Date("2026-01-01T00:00:00.000Z"),
        updatedAt: new Date("2026-01-01T00:00:00.000Z"),
      },
      {
        id: orgBId,
        name: "Frontier Grip Federation",
        slug: "frontier-grip-federation",
        accessCodeHash: codeHash,
        province: "KPK",
        city: "Peshawar",
        country: "PK",
        sanctioningBody: "ArmSphere Verified",
        status: "APPROVED",
        isOnboarded: true,
        onboardingCompletedAt: new Date("2026-02-01T00:00:00.000Z"),
        logoUrl: "avatars/existing-org-b.png",
        abbreviation: "FGF",
        bio: "Established league",
        socialHandle: "@frontiergrip",
        createdAt: new Date("2026-01-05T00:00:00.000Z"),
        updatedAt: new Date("2026-02-01T00:00:00.000Z"),
      }
    );

    testDbStore.users.push(
      {
        id: adminUserId,
        email: "admin@armsphere.com",
        username: "admin",
        role: UserRole.SYSTEM_ADMIN,
        fullName: "System Admin",
        isActive: true,
      },
      {
        id: athleteUserId,
        email: "athlete@armsphere.com",
        username: "athlete",
        role: UserRole.ATHLETE,
        fullName: "Athlete User",
        isActive: true,
      }
    );

    orgAToken = `Bearer ${generateAccessToken(
      { sub: orgAId, orgId: orgAId, orgName: "Pakistan Armwrestling League", role: "TOURNAMENT_OPERATOR" },
      undefined,
      "TOURNAMENT_OPERATOR",
      env.JWT_ACCESS_SECRET
    )}`;
    orgBToken = `Bearer ${generateAccessToken(
      { sub: orgBId, orgId: orgBId, orgName: "Frontier Grip Federation", role: "TOURNAMENT_OPERATOR" },
      undefined,
      "TOURNAMENT_OPERATOR",
      env.JWT_ACCESS_SECRET
    )}`;
    adminToken = `Bearer ${generateAccessToken(
      adminUserId,
      "admin@armsphere.com",
      UserRole.SYSTEM_ADMIN,
      env.JWT_ACCESS_SECRET
    )}`;
    athleteToken = `Bearer ${generateAccessToken(
      athleteUserId,
      "athlete@armsphere.com",
      UserRole.ATHLETE,
      env.JWT_ACCESS_SECRET
    )}`;
  });

  describe("First-Time Onboarding Transition", () => {
    it("transitions a newly created org from null onboardingCompletedAt to completed with abbreviation, bio, and socialHandle", async () => {
      const verifyRes = await request(app)
        .post("/organizations/verify-access")
        .send({ organizationId: orgAId, accessCode: "ORG-2026-TEST" });
      expect(verifyRes.status).toBe(200);
      expect(verifyRes.body.organization.onboardingCompletedAt).toBeNull();
      expect(verifyRes.body.organization.isOnboarded).toBe(false);

      const onboardRes = await request(app)
        .post(`/organizations/${orgAId}/onboard`)
        .set("Authorization", `Bearer ${verifyRes.body.token}`)
        .send({
          presidentName: "Qaiser Khan",
          foundationDate: "2018-05-10T00:00:00.000Z",
          province: "Punjab",
          city: "Lahore",
          shortCode: "pal",
          bio: "Premier sanctioned league in Pakistan.",
          contactEmail: "info@pal.pk",
          contactPhone: "+92 300 5551234",
          socialHandle: "@pal_official",
        });

      expect(onboardRes.status).toBe(200);
      const updated = onboardRes.body.organization;
      expect(updated.isOnboarded).toBe(true);
      expect(updated.onboardingCompletedAt).toBeTruthy();
      expect(updated.abbreviation).toBe("PAL");
      expect(updated.shortCode).toBe("PAL");
      expect(updated.bio).toBe("Premier sanctioned league in Pakistan.");
      expect(updated.description).toBe("Premier sanctioned league in Pakistan.");
      expect(updated.socialHandle).toBe("@pal_official");
      expect(updated.accessCodeHash).toBeUndefined();
    });

    it("preserves original onboardingCompletedAt timestamp for already-onboarded organizations", async () => {
      const originalTs = "2026-02-01T00:00:00.000Z";
      const res = await request(app)
        .post(`/organizations/${orgBId}/onboard`)
        .set("Authorization", orgBToken)
        .send({
          presidentName: "Updated Director",
          foundationDate: "2019-01-01T00:00:00.000Z",
          province: "KPK",
          city: "Peshawar",
        });

      expect(res.status).toBe(200);
      expect(new Date(res.body.organization.onboardingCompletedAt).toISOString()).toBe(originalTs);
    });
  });

  describe("Authorization & Cross-Org Isolation", () => {
    it("blocks unauthenticated requests across onboard, profile update, and logo routes", async () => {
      const [r1, r2, r3, r4] = await Promise.all([
        request(app).post(`/organizations/${orgAId}/onboard`).send({}),
        request(app).patch(`/organizations/${orgAId}`).send({ city: "Lahore" }),
        request(app).post(`/organizations/${orgAId}/logo`).send({}),
        request(app).delete(`/organizations/${orgAId}/logo`),
      ]);
      expect(r1.status).toBe(401);
      expect(r2.status).toBe(401);
      expect(r3.status).toBe(401);
      expect(r4.status).toBe(401);
    });

    it("forbids regular athletes and cross-organization operators from modifying another org", async () => {
      const validLogoPayload = {
        fileName: "crest.png",
        mimeType: "image/png",
        base64Data: VALID_PNG_BYTES.toString("base64"),
      };

      const athletePatch = await request(app)
        .patch(`/organizations/${orgAId}`)
        .set("Authorization", athleteToken)
        .send({ abbreviation: "HACK" });
      expect(athletePatch.status).toBe(403);

      const athleteLogo = await request(app)
        .post(`/organizations/${orgAId}/logo`)
        .set("Authorization", athleteToken)
        .send(validLogoPayload);
      expect(athleteLogo.status).toBe(403);

      const crossOrgOnboard = await request(app)
        .post(`/organizations/${orgBId}/onboard`)
        .set("Authorization", orgAToken)
        .send({
          presidentName: "Spoof",
          foundationDate: "2020-01-01T00:00:00.000Z",
          province: "Punjab",
          city: "Lahore",
        });
      expect(crossOrgOnboard.status).toBe(403);

      const crossOrgPatch = await request(app)
        .patch(`/organizations/${orgBId}`)
        .set("Authorization", orgAToken)
        .send({ abbreviation: "EVIL" });
      expect(crossOrgPatch.status).toBe(403);

      const crossOrgLogo = await request(app)
        .post(`/organizations/${orgBId}/logo`)
        .set("Authorization", orgAToken)
        .send(validLogoPayload);
      expect(crossOrgLogo.status).toBe(403);

      const crossOrgDelete = await request(app)
        .delete(`/organizations/${orgBId}/logo`)
        .set("Authorization", orgAToken);
      expect(crossOrgDelete.status).toBe(403);
    });
  });

  describe("Admin-Only Field Protection", () => {
    it.each([
      { status: "SUSPENDED" },
      { verified: true },
      { accessCode: "NEW-CODE-9999" },
      { affiliation: "WAF" },
      { sanctioningBody: "Fake WAF" },
      { isSuspended: true },
    ])("rejects PATCH attempting to modify Admin-owned field %j", async (forbiddenPayload) => {
      const res = await request(app)
        .patch(`/organizations/${orgAId}`)
        .set("Authorization", orgAToken)
        .send({ city: "Lahore", ...forbiddenPayload });

      expect(res.status).toBe(403);
      expect(testDbStore.organizations[0].status).toBe("APPROVED");
      expect(testDbStore.organizations[0].sanctioningBody).toBe("ArmSphere Verified");
    });

    it("allows safe profile updates via PATCH for the owning org and System Admin", async () => {
      const orgRes = await request(app)
        .patch(`/organizations/${orgAId}`)
        .set("Authorization", orgAToken)
        .send({
          abbreviation: "pal",
          city: "Lahore",
          province: "Punjab",
          bio: "Updated official league bio",
          socialHandle: "@pal_pk",
        });

      expect(orgRes.status).toBe(200);
      expect(orgRes.body.organization.abbreviation).toBe("PAL");
      expect(orgRes.body.organization.city).toBe("Lahore");
      expect(orgRes.body.organization.bio).toBe("Updated official league bio");
      expect(orgRes.body.organization.socialHandle).toBe("@pal_pk");

      const adminRes = await request(app)
        .patch(`/organizations/${orgAId}`)
        .set("Authorization", adminToken)
        .send({ bio: "Admin-verified edit" });
      expect(adminRes.status).toBe(200);
      expect(adminRes.body.organization.bio).toBe("Admin-verified edit");
    });
  });

  describe("Logo Upload Validation, Storage Reuse & Cleanup on Failure", () => {
    it("uploads valid PNG and WebP logos, stores fileKey in DB, and hydrates download URL", async () => {
      const uploadSpy = vi.spyOn(StorageService, "processAndUploadDirect").mockResolvedValue({
        fileKey: "avatars/org-a-crest.png",
        bucketName: env.B2_BUCKET_ATHLETE_AVATARS,
        sha256Hash: "abc123",
        mimeType: "image/png",
        size: VALID_PNG_BYTES.length,
      });
      vi.spyOn(StorageService, "generatePresignedDownloadUrl").mockResolvedValue(
        "https://cdn.example.test/signed/org-a-crest.png"
      );

      const pngRes = await request(app)
        .post(`/organizations/${orgAId}/logo`)
        .set("Authorization", orgAToken)
        .send({
          fileName: "crest.png",
          mimeType: "image/png",
          base64Data: `data:image/png;base64,${VALID_PNG_BYTES.toString("base64")}`,
        });

      expect(pngRes.status).toBe(200);
      expect(uploadSpy).toHaveBeenCalledWith(
        "AVATAR",
        "crest.png",
        "image/png",
        expect.any(Buffer),
        { validateMagicBytes: true }
      );
      expect(testDbStore.organizations[0].logoUrl).toBe("avatars/org-a-crest.png");
      expect(pngRes.body.organization.logoUrl).toBe(
        "https://cdn.example.test/signed/org-a-crest.png"
      );

      const webpRes = await request(app)
        .post(`/organizations/${orgAId}/logo`)
        .set("Authorization", orgAToken)
        .send({
          fileName: "crest.webp",
          mimeType: "image/webp",
          base64Data: VALID_WEBP_BYTES.toString("base64"),
        });
      expect(webpRes.status).toBe(200);
    });

    it("rejects spoofed magic bytes, invalid base64, unsupported MIME, and >2MB images", async () => {
      const spoofed = await request(app)
        .post(`/organizations/${orgAId}/logo`)
        .set("Authorization", orgAToken)
        .send({
          fileName: "fake.png",
          mimeType: "image/png",
          base64Data: Buffer.from("NOT_A_REAL_PNG_FILE").toString("base64"),
        });
      expect(spoofed.status).toBe(400);

      const badBase64 = await request(app)
        .post(`/organizations/${orgAId}/logo`)
        .set("Authorization", orgAToken)
        .send({
          fileName: "bad.png",
          mimeType: "image/png",
          base64Data: "!!!not-base64!!!",
        });
      expect(badBase64.status).toBe(400);

      const badMime = await request(app)
        .post(`/organizations/${orgAId}/logo`)
        .set("Authorization", orgAToken)
        .send({
          fileName: "anim.gif",
          mimeType: "image/gif",
          base64Data: VALID_PNG_BYTES.toString("base64"),
        });
      expect(badMime.status).toBe(400);

      const oversized = await request(app)
        .post(`/organizations/${orgAId}/logo`)
        .set("Authorization", orgAToken)
        .send({
          fileName: "huge.png",
          mimeType: "image/png",
          base64Data: Buffer.alloc(2 * 1024 * 1024 + 16, 0x89).toString("base64"),
        });
      expect(oversized.status).toBe(400);
    });

    it("deletes orphaned uploaded object if DB update fails", async () => {
      vi.spyOn(StorageService, "processAndUploadDirect").mockResolvedValue({
        fileKey: "avatars/orphan-crest.png",
        bucketName: env.B2_BUCKET_ATHLETE_AVATARS,
        sha256Hash: "def456",
        mimeType: "image/png",
        size: VALID_PNG_BYTES.length,
      });
      const deleteSpy = vi
        .spyOn(StorageService, "deletePrivateObject")
        .mockResolvedValue(undefined);
      const updateSpy = vi.spyOn(db, "update").mockImplementationOnce(() => {
        throw new Error("Simulated DB write failure");
      });

      const res = await request(app)
        .post(`/organizations/${orgAId}/logo`)
        .set("Authorization", orgAToken)
        .send({
          fileName: "crest.png",
          mimeType: "image/png",
          base64Data: VALID_PNG_BYTES.toString("base64"),
        });

      expect(res.status).toBe(500);
      expect(updateSpy).toHaveBeenCalled();
      expect(deleteSpy).toHaveBeenCalledWith(
        env.B2_BUCKET_ATHLETE_AVATARS,
        "avatars/orphan-crest.png"
      );
    });

    it("removes an existing organization logo and cleans up storage", async () => {
      const deleteSpy = vi
        .spyOn(StorageService, "deletePrivateObject")
        .mockResolvedValue(undefined);

      const res = await request(app)
        .delete(`/organizations/${orgBId}/logo`)
        .set("Authorization", orgBToken);

      expect(res.status).toBe(200);
      expect(res.body.organization.logoUrl).toBeNull();
      expect(testDbStore.organizations[1].logoUrl).toBeNull();
      expect(deleteSpy).toHaveBeenCalledWith(
        env.B2_BUCKET_ATHLETE_AVATARS,
        "avatars/existing-org-b.png"
      );
    });
  });

  describe("Tournament Event Enrichment Propagation", () => {
    it("attaches hydrated organizationLogoUrl and organizationAbbreviation to event payloads", async () => {
      vi.spyOn(StorageService, "generatePresignedDownloadUrl").mockResolvedValue(
        "https://cdn.example.test/signed/existing-org-b.png"
      );

      testDbStore.events.push({
        id: "99999999-9999-4444-8888-999999999999",
        name: "Frontier Cup 2026",
        status: "UPCOMING",
        organizationId: orgBId,
        startDate: new Date("2026-12-20T00:00:00.000Z"),
        endDate: new Date("2026-12-21T00:00:00.000Z"),
        registrationStart: new Date("2026-11-01T00:00:00.000Z"),
        registrationEnd: new Date("2026-12-19T00:00:00.000Z"),
        province: "KPK",
        city: "Peshawar",
        venue: "Arena Hall",
        capacity: 64,
      });

      const listRes = await request(app).get("/tournaments/events");
      expect(listRes.status).toBe(200);
      const evt = (listRes.body as any[]).find((e) => e.id === "99999999-9999-4444-8888-999999999999");
      expect(evt).toBeDefined();
      expect(evt.organizationAbbreviation).toBe("FGF");
      expect(evt.organizationShortCode).toBe("FGF");
      expect(evt.organizationLogoUrl).toBe("https://cdn.example.test/signed/existing-org-b.png");
    });
  });

  describe("ARM-POLISH-10X — Organization Social Links Normalization & Security", () => {
    it("normalizes handles and bare domains to strict https:// URLs on profile update", async () => {
      const res = await request(app)
        .patch(`/organizations/${orgBId}`)
        .set("Authorization", orgBToken)
        .send({
          socialLinks: {
            tiktok: "@pal_official",
            youtube: "@pal_channel",
            instagram: "instagram.com/pal_league",
            facebook: "facebook.com/pal",
            x: "@pal_x",
            whatsapp: "https://whatsapp.com/channel/0029Va12345",
            website: "armwrestling.pk",
          },
        });

      expect(res.status).toBe(200);
      const links = res.body.organization.socialLinks;
      expect(links.tiktok).toBe("https://www.tiktok.com/@pal_official");
      expect(links.youtube).toBe("https://www.youtube.com/@pal_channel");
      expect(links.instagram).toBe("https://instagram.com/pal_league");
      expect(links.facebook).toBe("https://facebook.com/pal");
      expect(links.x).toBe("https://x.com/pal_x");
      expect(links.whatsapp).toBe("https://whatsapp.com/channel/0029Va12345");
      expect(links.website).toBe("https://armwrestling.pk");
    });

    it("rejects javascript:, data:, vbscript:, file:, and http:// schemes in socialLinks", async () => {
      const unsafePayloads = [
        { website: "javascript:alert(1)" },
        { instagram: "data:text/html,<script>alert(1)</script>" },
        { tiktok: "vbscript:msgbox(1)" },
        { youtube: "file:///etc/passwd" },
        { facebook: "http://insecure.example.com/page" },
      ];
      for (const socialLinks of unsafePayloads) {
        const res = await request(app)
          .patch(`/organizations/${orgBId}`)
          .set("Authorization", orgBToken)
          .send({ socialLinks });
        expect(res.status).toBe(400);
      }
    });
  });
});

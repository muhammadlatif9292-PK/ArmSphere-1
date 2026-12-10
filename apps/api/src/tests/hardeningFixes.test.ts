import { describe, it, expect, vi, beforeEach, afterEach } from "vitest";
import { testDbStore } from "./setup.js";
import crypto from "crypto";
import supertest from "supertest";
import { app } from "../app.js";
import env from "../config/env.js";
import { EmailDeliveryService } from "../services/emailDelivery.js";
import { SessionSecurityService, isPrivateOrLocalIp } from "../services/sessionSecurity.js";
import { SocialAuthService } from "../services/socialAuth.js";

function toBase64Url(input: Buffer | string): string {
  const buf = typeof input === "string" ? Buffer.from(input, "utf-8") : input;
  return buf.toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

function signTestRs256Jwt(
  payload: Record<string, unknown>,
  privateKey: crypto.KeyObject,
  kid: string
): string {
  const header = toBase64Url(JSON.stringify({ alg: "RS256", typ: "JWT", kid }));
  const body = toBase64Url(JSON.stringify(payload));
  const signingInput = `${header}.${body}`;
  const sig = crypto.sign("RSA-SHA256", Buffer.from(signingInput, "utf-8"), privateKey);
  return `${signingInput}.${toBase64Url(sig)}`;
}

describe("Production Hardening Fixes (Email, GeoIP, OAuth JWKS/State, Internal Cron)", () => {
  beforeEach(() => {
    testDbStore.users.length = 0;
    testDbStore.userSessions.length = 0;
    EmailDeliveryService.disableTestCapture();
    SessionSecurityService.clearLocationCache();
    SocialAuthService.clearJwksCache();
  });

  afterEach(() => {
    vi.restoreAllMocks();
    EmailDeliveryService.disableTestCapture();
    SessionSecurityService.clearLocationCache();
    SocialAuthService.clearJwksCache();
  });

  describe("EmailDeliveryService", () => {
    it("dispatches password reset emails through Resend when RESEND_API_KEY is configured", async () => {
      vi.spyOn(env, "RESEND_API_KEY", "get").mockReturnValue("re_test_live_key_123");
      const fetchMock = vi.spyOn(globalThis, "fetch").mockResolvedValue(
        new Response(JSON.stringify({ id: "email_123" }), { status: 200 })
      );

      await EmailDeliveryService.sendPasswordResetEmail({
        to: "athlete@example.com",
        resetToken: "reset-secret-token-abc",
        expiresAt: new Date(Date.now() + 30 * 60 * 1000),
      });

      expect(fetchMock).toHaveBeenCalledTimes(1);
      const [url, init] = fetchMock.mock.calls[0];
      expect(url).toBe("https://api.resend.com/emails");
      expect((init?.headers as Record<string, string>)["Authorization"]).toBe(
        "Bearer re_test_live_key_123"
      );
      const sentBody = JSON.parse(String(init?.body));
      expect(sentBody.to).toEqual(["athlete@example.com"]);
      expect(sentBody.text).toContain("reset-secret-token-abc");
    });

    it("dispatches verification emails through SendGrid when SENDGRID_API_KEY is configured", async () => {
      vi.spyOn(env, "RESEND_API_KEY", "get").mockReturnValue("");
      vi.spyOn(env, "SENDGRID_API_KEY", "get").mockReturnValue("SG.test_key_456");
      const fetchMock = vi.spyOn(globalThis, "fetch").mockResolvedValue(
        new Response("", { status: 202 })
      );

      await EmailDeliveryService.sendEmailVerificationEmail({
        to: "verify@example.com",
        verifyToken: "verify-token-xyz",
        expiresAt: new Date(Date.now() + 60 * 60 * 1000),
      });

      expect(fetchMock).toHaveBeenCalledTimes(1);
      const [url] = fetchMock.mock.calls[0];
      expect(url).toBe("https://api.sendgrid.com/v3/mail/send");
    });

    it("fails closed in production if neither RESEND_API_KEY nor SENDGRID_API_KEY is configured", async () => {
      vi.spyOn(env, "NODE_ENV", "get").mockReturnValue("production");
      vi.spyOn(env, "RESEND_API_KEY", "get").mockReturnValue("");
      vi.spyOn(env, "SENDGRID_API_KEY", "get").mockReturnValue("");

      await expect(
        EmailDeliveryService.sendPasswordResetEmail({
          to: "athlete@example.com",
          resetToken: "tok-123",
          expiresAt: new Date(Date.now() + 10000),
        })
      ).rejects.toThrow(/not configured in production/i);
    });
  });

  describe("SessionSecurityService (No Fake MD5 GeoIP)", () => {
    it("identifies private, loopback, and CGNAT IPs as local with null coordinates", () => {
      expect(isPrivateOrLocalIp("127.0.0.1")).toBe(true);
      expect(isPrivateOrLocalIp("10.0.0.5")).toBe(true);
      expect(isPrivateOrLocalIp("192.168.1.20")).toBe(true);
      expect(isPrivateOrLocalIp("100.64.12.9")).toBe(true);
      expect(isPrivateOrLocalIp("172.20.1.2")).toBe(true);
      expect(isPrivateOrLocalIp("39.50.10.22")).toBe(false);

      const loc = SessionSecurityService.getIpLocation("127.0.0.1");
      expect(loc.source).toBe("local");
      expect(loc.lat).toBeNull();
      expect(loc.lon).toBeNull();
    });

    it("does NOT fabricate MD5 coordinates or false impossible-travel alerts when proxy geo headers are absent", async () => {
      const locA = SessionSecurityService.getIpLocation("39.50.10.22");
      expect(locA.source).toBe("unknown");
      expect(locA.lat).toBeNull();
      expect(locA.lon).toBeNull();

      testDbStore.userSessions.push({
        id: "sess-1",
        userId: "user-pk-1",
        ipAddress: "39.50.10.22",
        userAgent: "ArmSphereAndroid/1.0",
        isRevoked: false,
        createdAt: new Date(Date.now() - 5 * 60 * 1000),
      });

      const evaluation = await SessionSecurityService.evaluateLoginSession(
        "user-pk-1",
        "119.155.20.44",
        "ArmSphereAndroid/1.0",
        "en-PK"
      );

      expect(evaluation.impossibleTravelDetected).toBe(false);
      // Same UA with non-empty Accept-Language must NOT false-alarm as a new device
      expect(evaluation.isNewDevice).toBe(false);
    });

    it("detects genuine impossible travel ONLY when both IPs have verified edge-proxy coordinates", async () => {
      // Previous session in Rawalpindi, Pakistan 10 minutes ago
      SessionSecurityService.recordIpLocation("39.50.10.22", {
        lat: 33.5651,
        lon: 73.0169,
        city: "Rawalpindi",
        country: "PK",
      });

      testDbStore.userSessions.push({
        id: "sess-pk-1",
        userId: "user-pk-2",
        ipAddress: "39.50.10.22",
        userAgent: "ArmSphereAndroid/1.0",
        isRevoked: false,
        createdAt: new Date(Date.now() - 10 * 60 * 1000),
      });

      // Login from London, UK 10 minutes later (~6000 km -> ~36,000 km/h)
      const evaluation = await SessionSecurityService.evaluateLoginSession(
        "user-pk-2",
        "81.2.69.142",
        "ArmSphereAndroid/1.0",
        "en-GB",
        { lat: 51.5074, lon: -0.1278, city: "London", country: "GB" }
      );

      expect(evaluation.impossibleTravelDetected).toBe(true);
    });
  });

  describe("SocialAuthService (JWKS Verification, HMAC State, email_verified)", () => {
    it("verifies a valid RS256 OIDC id_token against JWKS and rejects tampered signatures or wrong audience", async () => {
      const { publicKey, privateKey } = crypto.generateKeyPairSync("rsa", {
        modulusLength: 2048,
      });
      const publicJwk = {
        ...publicKey.export({ format: "jwk" }),
        kid: "test-key-1",
        alg: "RS256",
        use: "sig",
      };

      vi.spyOn(globalThis, "fetch").mockResolvedValue(
        new Response(JSON.stringify({ keys: [publicJwk] }), { status: 200 })
      );

      const now = Math.floor(Date.now() / 1000);
      const validToken = signTestRs256Jwt(
        {
          sub: "google-sub-789",
          email: "champ@armsphere.com",
          email_verified: true,
          name: "Pakistani Champ",
          iss: "https://accounts.google.com",
          aud: "google-client-id-prod",
          exp: now + 3600,
        },
        privateKey,
        "test-key-1"
      );

      const claims = await SocialAuthService.verifyOidcIdToken(validToken, {
        jwksUri: "https://www.googleapis.com/oauth2/v3/certs",
        expectedIssuers: ["https://accounts.google.com"],
        expectedAudience: "google-client-id-prod",
      });
      expect(claims.sub).toBe("google-sub-789");
      expect(claims.email).toBe("champ@armsphere.com");

      // Tamper with payload without re-signing -> must reject
      const parts = validToken.split(".");
      const tamperedPayload = toBase64Url(
        JSON.stringify({
          sub: "attacker-sub",
          email: "admin@armsphere.com",
          iss: "https://accounts.google.com",
          aud: "google-client-id-prod",
          exp: now + 3600,
        })
      );
      await expect(
        SocialAuthService.verifyOidcIdToken(`${parts[0]}.${tamperedPayload}.${parts[2]}`, {
          jwksUri: "https://www.googleapis.com/oauth2/v3/certs",
          expectedIssuers: ["https://accounts.google.com"],
          expectedAudience: "google-client-id-prod",
        })
      ).rejects.toThrow(/signature verification failed/i);

      // Wrong audience -> must reject
      await expect(
        SocialAuthService.verifyOidcIdToken(validToken, {
          jwksUri: "https://www.googleapis.com/oauth2/v3/certs",
          expectedIssuers: ["https://accounts.google.com"],
          expectedAudience: "different-client-id",
        })
      ).rejects.toThrow(/audience mismatch/i);
    });

    it("creates and verifies HMAC-signed OAuth CSRF state tokens and rejects tampered or cross-provider state", () => {
      const state = SocialAuthService.createOAuthState("google", "mobile");
      const ok = SocialAuthService.verifyOAuthState(state, "google");
      expect(ok).toEqual({ valid: true, platform: "mobile" });

      const wrongProvider = SocialAuthService.verifyOAuthState(state, "apple");
      expect(wrongProvider.valid).toBe(false);

      const tampered = `${state.slice(0, -2)}xx`;
      expect(SocialAuthService.verifyOAuthState(tampered, "google").valid).toBe(false);
    });

    it("blocks automatic account linking when social provider does not assert email_verified === true", async () => {
      testDbStore.users.push({
        id: "existing-user-1",
        email: "target@armsphere.com",
        username: "target_athlete",
        fullName: "Target Athlete",
        passwordHash: "hashed",
        role: "ATHLETE",
        isActive: true,
      });

      await expect(
        SocialAuthService.authenticateSocialProfile({
          id: "unverified-social-1",
          email: "target@armsphere.com",
          name: "Attacker",
          provider: "google",
          emailVerified: false,
        })
      ).rejects.toThrow(/Verify your email/i);
    });
  });

  describe("Internal Scheduled Jobs Cron Route & CSRF Exemption", () => {
    it("accepts POST and GET with X-Cron-Secret or Bearer CRON_SECRET even when CSRF middleware is enforced", async () => {
      const postRes = await supertest(app)
        .post("/api/v1/internal/scheduled-jobs/run")
        .set("x-test-force-csrf", "true")
        .set("X-Cron-Secret", env.CRON_SECRET)
        .send();

      expect(postRes.status).toBe(200);
      expect(postRes.body.success).toBe(true);

      const getRes = await supertest(app)
        .get("/api/v1/internal/scheduled-jobs/run")
        .set("x-test-force-csrf", "true")
        .set("Authorization", `Bearer ${env.CRON_SECRET}`);

      expect(getRes.status).toBe(200);
      expect(getRes.body.success).toBe(true);

      const badRes = await supertest(app)
        .post("/api/v1/internal/scheduled-jobs/run")
        .set("x-test-force-csrf", "true")
        .set("X-Cron-Secret", "wrong-secret")
        .send();

      expect(badRes.status).toBe(401);
    });
  });
});

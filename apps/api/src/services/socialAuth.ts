import { eq } from "drizzle-orm";
import { db } from "../config/db.js";
import { users, userSessions } from "@armsphere/db-schema";
import { generateAccessToken, generateRefreshToken } from "@armsphere/cryptography";
import { v4 as uuidv4 } from "uuid";
import crypto from "crypto";
import { BadRequestError, logger } from "@armsphere/core";
import env from "../config/env.js";
import { auditLedgerService } from "./auditLedger.js";
import { WaitlistService } from "./waitlist.js";
import { safeSecretCompare } from "../middlewares/security.js";

function sha256(content: string): string {
  return crypto.createHash("sha256").update(content).digest("hex");
}

function base64UrlToBuffer(input: string): Buffer {
  const padded = input.replace(/-/g, "+").replace(/_/g, "/") + "=".repeat((4 - (input.length % 4)) % 4);
  return Buffer.from(padded, "base64");
}

function bufferToBase64Url(buf: Buffer): string {
  return buf.toString("base64").replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

// Newer @types/node exposes the WebCrypto JWK type at `crypto.webcrypto.JsonWebKey`
// (`crypto.JsonWebKey` is not exported); `kid` is JOSE-only, so it is added here.
interface JwkKey extends crypto.webcrypto.JsonWebKey {
  kid?: string;
  [key: string]: unknown;
}

interface JwksCacheEntry {
  keys: JwkKey[];
  expiresAt: number;
}

const JWKS_CACHE_TTL_MS = 60 * 60 * 1000; // 1 hour
const jwksCache = new Map<string, JwksCacheEntry>();

const GOOGLE_JWKS_URI = "https://www.googleapis.com/oauth2/v3/certs";
const GOOGLE_ISSUERS = ["https://accounts.google.com", "accounts.google.com"];
const APPLE_JWKS_URI = "https://appleid.apple.com/auth/keys";
const APPLE_ISSUERS = ["https://appleid.apple.com"];
const OAUTH_STATE_TTL_MS = 10 * 60 * 1000; // 10 minutes

export interface VerifiedIdTokenClaims {
  sub: string;
  email?: string;
  email_verified?: boolean | string;
  name?: string;
  given_name?: string;
  iss?: string;
  aud?: string | string[];
  exp?: number;
  nbf?: number;
}

export interface SocialProfile {
  id: string;
  email: string;
  name: string;
  provider: "google" | "apple";
  emailVerified?: boolean;
}

export class SocialAuthService {
  /**
   * Clears cached JWKS entries (useful in tests).
   */
  static clearJwksCache(): void {
    jwksCache.clear();
  }

  /**
   * Fetches and caches a provider's JSON Web Key Set (JWKS).
   */
  private static async fetchJwks(jwksUri: string, forceRefresh = false): Promise<JwkKey[]> {
    const cached = jwksCache.get(jwksUri);
    if (!forceRefresh && cached && cached.expiresAt > Date.now()) {
      return cached.keys;
    }

    const response = await fetch(jwksUri, {
      method: "GET",
      headers: { Accept: "application/json" },
    });
    if (!response.ok) {
      throw new BadRequestError(`Failed to fetch OIDC signing keys (HTTP ${response.status}).`);
    }

    const body = (await response.json()) as { keys?: JwkKey[] };
    if (!Array.isArray(body?.keys) || body.keys.length === 0) {
      throw new BadRequestError("OIDC provider returned an empty JWKS key set.");
    }

    jwksCache.set(jwksUri, {
      keys: body.keys,
      expiresAt: Date.now() + JWKS_CACHE_TTL_MS,
    });
    return body.keys;
  }

  /**
   * Cryptographically verifies an OIDC ID token (JWT) against the provider's JWKS
   * and validates issuer, audience, and expiration claims.
   */
  static async verifyOidcIdToken(
    idToken: string,
    options: {
      jwksUri: string;
      expectedIssuers: string[];
      expectedAudience: string;
      clockSkewSeconds?: number;
    }
  ): Promise<VerifiedIdTokenClaims> {
    const parts = idToken.split(".");
    if (parts.length !== 3) {
      throw new BadRequestError("Malformed OIDC id_token format.");
    }

    const [encodedHeader, encodedPayload, encodedSignature] = parts;
    let header: { alg?: string; kid?: string };
    let payload: VerifiedIdTokenClaims;

    try {
      header = JSON.parse(base64UrlToBuffer(encodedHeader).toString("utf-8"));
      payload = JSON.parse(base64UrlToBuffer(encodedPayload).toString("utf-8"));
    } catch {
      throw new BadRequestError("Unable to parse OIDC id_token header or payload.");
    }

    if (header.alg !== "RS256" && header.alg !== "ES256") {
      throw new BadRequestError(`Unsupported OIDC id_token algorithm: ${header.alg || "none"}.`);
    }

    let keys = await this.fetchJwks(options.jwksUri, false);
    let jwk = header.kid ? keys.find((k) => k.kid === header.kid) : keys[0];

    // Support seamless key rotation: retry once with fresh JWKS if kid wasn't cached
    if (!jwk && header.kid) {
      keys = await this.fetchJwks(options.jwksUri, true);
      jwk = keys.find((k) => k.kid === header.kid);
    }

    if (!jwk) {
      throw new BadRequestError("No matching OIDC signing key found for id_token.");
    }

    const signingInput = Buffer.from(`${encodedHeader}.${encodedPayload}`, "utf-8");
    const signature = base64UrlToBuffer(encodedSignature);
    const publicKey = crypto.createPublicKey({ key: jwk, format: "jwk" });

    const verified =
      header.alg === "RS256"
        ? crypto.verify("RSA-SHA256", signingInput, publicKey, signature)
        : crypto.verify("SHA256", signingInput, { key: publicKey, dsaEncoding: "ieee-p1363" }, signature);

    if (!verified) {
      throw new BadRequestError("OIDC id_token cryptographic signature verification failed.");
    }

    const nowSec = Math.floor(Date.now() / 1000);
    const skew = options.clockSkewSeconds ?? 60;

    if (!payload.iss || !options.expectedIssuers.includes(payload.iss)) {
      throw new BadRequestError("OIDC id_token issuer mismatch.");
    }

    const audList = Array.isArray(payload.aud) ? payload.aud : payload.aud ? [payload.aud] : [];
    if (!audList.includes(options.expectedAudience)) {
      throw new BadRequestError("OIDC id_token audience mismatch.");
    }

    if (typeof payload.exp !== "number" || payload.exp + skew < nowSec) {
      throw new BadRequestError("OIDC id_token has expired.");
    }

    if (typeof payload.nbf === "number" && payload.nbf - skew > nowSec) {
      throw new BadRequestError("OIDC id_token is not active yet.");
    }

    if (!payload.sub || typeof payload.sub !== "string") {
      throw new BadRequestError("OIDC id_token is missing subject (sub).");
    }

    return payload;
  }

  /**
   * Creates an HMAC-SHA256 signed OAuth CSRF state token binding provider,
   * platform, nonce, and expiry timestamp.
   */
  static createOAuthState(provider: "google" | "apple", platform: "web" | "mobile" = "web"): string {
    const payload = {
      p: provider,
      pl: platform === "mobile" ? "mobile" : "web",
      n: crypto.randomBytes(12).toString("hex"),
      exp: Date.now() + OAUTH_STATE_TTL_MS,
    };
    const encoded = bufferToBase64Url(Buffer.from(JSON.stringify(payload), "utf-8"));
    const sig = bufferToBase64Url(
      crypto.createHmac("sha256", env.JWT_ACCESS_SECRET).update(encoded).digest()
    );
    return `${encoded}.${sig}`;
  }

  /**
   * Verifies an HMAC-signed OAuth state token in constant time and checks TTL & provider.
   */
  static verifyOAuthState(
    state: string | undefined,
    expectedProvider: "google" | "apple"
  ): { valid: true; platform: "web" | "mobile" } | { valid: false; reason: string } {
    if (!state || typeof state !== "string") {
      return { valid: false, reason: "Missing OAuth state parameter." };
    }
    const dotIdx = state.indexOf(".");
    if (dotIdx <= 0 || dotIdx === state.length - 1) {
      return { valid: false, reason: "Malformed OAuth state parameter." };
    }
    const encoded = state.slice(0, dotIdx);
    const providedSig = state.slice(dotIdx + 1);
    const expectedSig = bufferToBase64Url(
      crypto.createHmac("sha256", env.JWT_ACCESS_SECRET).update(encoded).digest()
    );
    if (!safeSecretCompare(providedSig, expectedSig)) {
      return { valid: false, reason: "Invalid OAuth state signature." };
    }
    try {
      const parsed = JSON.parse(base64UrlToBuffer(encoded).toString("utf-8")) as {
        p?: string;
        pl?: string;
        exp?: number;
      };
      if (parsed.p !== expectedProvider) {
        return { valid: false, reason: "OAuth state provider mismatch." };
      }
      if (typeof parsed.exp !== "number" || parsed.exp < Date.now()) {
        return { valid: false, reason: "OAuth state has expired." };
      }
      return { valid: true, platform: parsed.pl === "mobile" ? "mobile" : "web" };
    } catch {
      return { valid: false, reason: "Corrupted OAuth state payload." };
    }
  }

  /**
   * Generates Google OAuth redirect URL.
   */
  static getGoogleAuthUrl(state: string, redirectUri: string): string {
    const clientId = env.GOOGLE_CLIENT_ID || "MOCK_GOOGLE_CLIENT_ID";
    const scope = encodeURIComponent("openid email profile");
    return `https://accounts.google.com/o/oauth2/v2/auth?client_id=${encodeURIComponent(clientId)}&redirect_uri=${encodeURIComponent(
      redirectUri
    )}&response_type=code&scope=${scope}&state=${encodeURIComponent(state)}&prompt=select_account`;
  }

  /**
   * Generates Apple OAuth redirect URL.
   */
  static getAppleAuthUrl(state: string, redirectUri: string): string {
    const clientId = env.APPLE_CLIENT_ID || "MOCK_APPLE_CLIENT_ID";
    const scope = encodeURIComponent("name email");
    return `https://appleid.apple.com/auth/authorize?client_id=${encodeURIComponent(clientId)}&redirect_uri=${encodeURIComponent(
      redirectUri
    )}&response_type=code&scope=${scope}&response_mode=form_post&state=${encodeURIComponent(state)}`;
  }

  /**
   * Exchanges authorization code for Google profile information and cryptographically
   * verifies the returned OIDC id_token against Google's JWKS keys.
   * Mock profiles exist ONLY for non-production developer convenience.
   * SECURITY: in production a missing/mock code is always rejected.
   */
  static async exchangeGoogleCode(code: string, redirectUri: string): Promise<SocialProfile> {
    const hasCredentials = !!(env.GOOGLE_CLIENT_ID && env.GOOGLE_CLIENT_SECRET);

    if ((!hasCredentials || !code || code.startsWith("mock_")) && env.NODE_ENV !== "production") {
      logger.warn("Google OAuth credentials missing or mock code provided. Using simulated profile (non-production only).");
      return {
        id: "google-mock-id-123456",
        email: "mock.google.athlete@armsphere.com",
        name: "Mock Google Athlete",
        provider: "google",
        emailVerified: true,
      };
    }

    if (!code || code.startsWith("mock_")) {
      throw new BadRequestError("A valid Google authorization code is required.");
    }

    try {
      const tokenResponse = await fetch("https://oauth2.googleapis.com/token", {
        method: "POST",
        headers: { "Content-Type": "application/x-www-form-urlencoded" },
        body: new URLSearchParams({
          code,
          client_id: env.GOOGLE_CLIENT_ID,
          client_secret: env.GOOGLE_CLIENT_SECRET,
          redirect_uri: redirectUri,
          grant_type: "authorization_code",
        }).toString(),
      });

      const tokenData: any = await tokenResponse.json();
      if (!tokenResponse.ok || !tokenData.id_token) {
        throw new BadRequestError("Failed to retrieve id_token from Google OAuth callback.");
      }

      const decodedPayload = await this.verifyOidcIdToken(tokenData.id_token, {
        jwksUri: GOOGLE_JWKS_URI,
        expectedIssuers: GOOGLE_ISSUERS,
        expectedAudience: env.GOOGLE_CLIENT_ID,
      });

      if (!decodedPayload.email) {
        throw new BadRequestError("Google OAuth id_token did not include an email address.");
      }

      return {
        id: decodedPayload.sub,
        email: decodedPayload.email,
        name: decodedPayload.name || decodedPayload.given_name || "Google User",
        provider: "google",
        emailVerified: decodedPayload.email_verified === true || decodedPayload.email_verified === "true",
      };
    } catch (error: any) {
      logger.error({ error: error.message }, "Google OAuth token exchange failed");
      throw new BadRequestError(`Google auth exchange failed: ${error.message}`);
    }
  }

  /**
   * Exchanges authorization code for Apple profile information and cryptographically
   * verifies the returned OIDC id_token against Apple's JWKS keys.
   * Mock profiles exist ONLY for non-production developer convenience.
   * SECURITY: in production a missing/mock code is always rejected.
   */
  static async exchangeAppleCode(code: string, redirectUri: string): Promise<SocialProfile> {
    const hasCredentials = !!(env.APPLE_CLIENT_ID && env.APPLE_CLIENT_SECRET);

    if ((!hasCredentials || !code || code.startsWith("mock_")) && env.NODE_ENV !== "production") {
      logger.warn("Apple OAuth credentials missing or mock code provided. Using simulated profile (non-production only).");
      return {
        id: "apple-mock-id-987654",
        email: "mock.apple.athlete@armsphere.com",
        name: "Mock Apple Athlete",
        provider: "apple",
        emailVerified: true,
      };
    }

    if (!code || code.startsWith("mock_")) {
      throw new BadRequestError("A valid Apple authorization code is required.");
    }

    try {
      const tokenResponse = await fetch("https://appleid.apple.com/auth/token", {
        method: "POST",
        headers: { "Content-Type": "application/x-www-form-urlencoded" },
        body: new URLSearchParams({
          code,
          client_id: env.APPLE_CLIENT_ID,
          client_secret: env.APPLE_CLIENT_SECRET,
          redirect_uri: redirectUri,
          grant_type: "authorization_code",
        }).toString(),
      });

      const tokenData: any = await tokenResponse.json();
      if (!tokenResponse.ok || !tokenData.id_token) {
        throw new BadRequestError("Failed to retrieve id_token from Apple OAuth callback.");
      }

      const decodedPayload = await this.verifyOidcIdToken(tokenData.id_token, {
        jwksUri: APPLE_JWKS_URI,
        expectedIssuers: APPLE_ISSUERS,
        expectedAudience: env.APPLE_CLIENT_ID,
      });

      if (!decodedPayload.email) {
        throw new BadRequestError("Apple OAuth id_token did not include an email address.");
      }

      return {
        id: decodedPayload.sub,
        email: decodedPayload.email,
        name: "Apple User", // Apple only sends user name on first auth
        provider: "apple",
        emailVerified: decodedPayload.email_verified === true || decodedPayload.email_verified === "true",
      };
    } catch (error: any) {
      logger.error({ error: error.message }, "Apple OAuth token exchange failed");
      throw new BadRequestError(`Apple auth exchange failed: ${error.message}`);
    }
  }

  /**
   * Implements account linking and merge logic for a social profile.
   * Only auto-links an existing email-matched account when the OIDC provider
   * asserts email_verified === true.
   */
  static async authenticateSocialProfile(profile: SocialProfile, context?: { ipAddress?: string; userAgent?: string }) {
    const emailLower = profile.email.toLowerCase().trim();

    // 1. Look for user by social ID
    let user;
    if (profile.provider === "google") {
      const [u] = await db.select().from(users).where(eq((users as any).googleId, profile.id)).limit(1);
      user = u;
    } else {
      const [u] = await db.select().from(users).where(eq((users as any).appleId, profile.id)).limit(1);
      user = u;
    }

    // 2. Existing account merge logic: Check if user exists by email but not linked yet
    if (!user) {
      const [existingUserByEmail] = await db.select().from(users).where(eq(users.email, emailLower)).limit(1);

      if (existingUserByEmail) {
        if (profile.emailVerified !== true) {
          throw new BadRequestError(
            "An account with this email already exists. Verify your email with your sign-in provider before linking."
          );
        }

        const updateData: any = { updatedAt: new Date() };
        if (profile.provider === "google") {
          updateData.googleId = profile.id;
        } else {
          updateData.appleId = profile.id;
        }

        const [updatedUser] = await db
          .update(users)
          .set(updateData)
          .where(eq(users.id, existingUserByEmail.id))
          .returning();

        user = updatedUser;

        await auditLedgerService.logEvent({
          actorId: user.id,
          entityType: "USER",
          entityId: user.id,
          action: "AUTH_SOCIAL_ACCOUNT_LINKED",
          payload: { provider: profile.provider, email: emailLower },
        });

        logger.info({ userId: user.id, provider: profile.provider }, "Successfully linked and merged social identity to existing account.");
      } else {
        // 3. Create a brand new account for this social profile
        const username = `${profile.provider}_${crypto.randomBytes(4).toString("hex")}`;
        const randomPasswordHash = `SOCIAL_AUTH_ONLY_${crypto.randomBytes(16).toString("hex")}`;
        const userId = uuidv4();

        const insertData: any = {
          id: userId,
          email: emailLower,
          username,
          fullName: profile.name,
          passwordHash: randomPasswordHash,
          profileQrCode: `ARMSPHERE-ATHLETE-QR:${userId}`,
          role: "ATHLETE",
          isActive: true,
        };

        if (profile.provider === "google") {
          insertData.googleId = profile.id;
        } else {
          insertData.appleId = profile.id;
        }

        const [newUser] = await db.insert(users).values(insertData).returning();
        user = newUser;

        await WaitlistService.grantLaunchWaveForNewUserIfEligible(
          user.id,
          user.createdAt ? new Date(user.createdAt) : new Date()
        );

        await auditLedgerService.logEvent({
          actorId: user.id,
          entityType: "USER",
          entityId: user.id,
          action: "AUTH_SOCIAL_REGISTERED",
          payload: { provider: profile.provider, email: emailLower },
        });

        logger.info({ userId: user.id, provider: profile.provider }, "Created brand new social login account.");
      }
    } else {
      await auditLedgerService.logEvent({
        actorId: user.id,
        entityType: "USER",
        entityId: user.id,
        action: "AUTH_SOCIAL_LOGIN",
        payload: { provider: profile.provider, email: emailLower },
      });
    }

    if (!user.isActive) {
      throw new BadRequestError("Your user account has been disabled. Please contact support.");
    }

    // 4. Issue standard tokens
    const tokenFamily = uuidv4();
    const accessToken = generateAccessToken(user.id, user.email, user.role as any, env.JWT_ACCESS_SECRET);
    const refreshToken = generateRefreshToken(user.id, user.email, user.role as any, tokenFamily, env.JWT_REFRESH_SECRET);

    const refreshTokenHash = sha256(refreshToken);
    const expiresAt = new Date(Date.now() + 30 * 24 * 60 * 60 * 1000); // 30 days

    await db.insert(userSessions).values({
      userId: user.id,
      tokenFamily,
      refreshTokenHash,
      isRevoked: false,
      expiresAt,
      ipAddress: context?.ipAddress || "unknown-ip",
      userAgent: context?.userAgent || "unknown-ua",
    });

    const { passwordHash, ...userResponse } = user;
    const profileQrCode =
      (user as any).profileQrCode || `ARMSPHERE-ATHLETE-QR:${user.id}`;
    return {
      user: {
        ...userResponse,
        profileQrCode,
      },
      accessToken,
      refreshToken,
    };
  }

  /**
   * Prepares deep link redirect payload for Flutter/mobile clients.
   * Format: armsphere://auth/callback?accessToken=...&refreshToken=...
   */
  static getMobileDeepLink(accessToken: string, refreshToken: string): string {
    return `armsphere://auth/callback?accessToken=${encodeURIComponent(accessToken)}&refreshToken=${encodeURIComponent(refreshToken)}`;
  }
}

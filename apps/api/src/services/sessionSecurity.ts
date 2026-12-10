import crypto from "crypto";
import { eq, and, desc } from "drizzle-orm";
import { db } from "../config/db.js";
import { userSessions } from "@armsphere/db-schema";
import { logger } from "@armsphere/core";
import { auditLedgerService } from "./auditLedger.js";

export interface IpLocation {
  lat: number | null;
  lon: number | null;
  city: string;
  country: string;
  source: "local" | "proxy_header" | "cache" | "unknown";
}

export interface GeoHeaderHint {
  lat?: number | null;
  lon?: number | null;
  city?: string | null;
  country?: string | null;
}

interface CachedIpLocation {
  location: IpLocation;
  expiresAt: number;
}

const IP_LOCATION_CACHE_TTL_MS = 24 * 60 * 60 * 1000;
const IP_LOCATION_CACHE_MAX = 4096;
const ipLocationCache = new Map<string, CachedIpLocation>();

function isValidCoordinate(lat: unknown, lon: unknown): lat is number {
  return (
    typeof lat === "number" &&
    typeof lon === "number" &&
    Number.isFinite(lat) &&
    Number.isFinite(lon) &&
    lat >= -90 &&
    lat <= 90 &&
    lon >= -180 &&
    lon <= 180 &&
    !(lat === 0 && lon === 0)
  );
}

export function isPrivateOrLocalIp(ip: string): boolean {
  const clean = ip.trim().replace(/^::ffff:/i, "").toLowerCase();
  if (
    !clean ||
    clean === "::1" ||
    clean === "localhost" ||
    clean === "unknown-ip" ||
    clean.startsWith("127.") ||
    clean.startsWith("10.") ||
    clean.startsWith("192.168.") ||
    clean.startsWith("169.254.") ||
    clean.startsWith("fc") ||
    clean.startsWith("fd") ||
    clean.startsWith("fe80:")
  ) {
    return true;
  }

  // 172.16.0.0/12 (private) and 100.64.0.0/10 (carrier-grade NAT)
  const parts = clean.split(".").map((p) => Number(p));
  if (parts.length === 4 && parts.every((n) => Number.isInteger(n) && n >= 0 && n <= 255)) {
    if (parts[0] === 172 && parts[1] >= 16 && parts[1] <= 31) return true;
    if (parts[0] === 100 && parts[1] >= 64 && parts[1] <= 127) return true;
  }

  return false;
}

export class SessionSecurityService {
  /**
   * Generates a deterministic device fingerprint from user-agent (normalized consistently
   * with the columns persisted on user_sessions).
   */
  static generateFingerprint(userAgent: string, acceptLanguage: string = ""): string {
    const normalizedUa = (userAgent || "unknown-ua").trim();
    const normalizedLang = (acceptLanguage || "").trim().toLowerCase();
    const raw = normalizedLang ? `${normalizedUa}|${normalizedLang}` : normalizedUa;
    return crypto.createHash("sha256").update(raw).digest("hex");
  }

  /**
   * Stores a verified edge-proxy geolocation observation for an IP so subsequent
   * impossible-travel comparisons use real coordinates instead of fabricated guesses.
   */
  static recordIpLocation(ip: string, hint: GeoHeaderHint): IpLocation | null {
    const cleanIp = ip.trim().replace(/^::ffff:/i, "");
    if (!cleanIp || isPrivateOrLocalIp(cleanIp)) {
      return null;
    }

    if (!isValidCoordinate(hint.lat, hint.lon)) {
      return null;
    }

    const location: IpLocation = {
      lat: hint.lat,
      lon: hint.lon as number,
      city: (hint.city || "Unknown").trim() || "Unknown",
      country: (hint.country || "UNKNOWN").trim().toUpperCase() || "UNKNOWN",
      source: "proxy_header",
    };

    if (ipLocationCache.size >= IP_LOCATION_CACHE_MAX) {
      const now = Date.now();
      for (const [k, entry] of ipLocationCache.entries()) {
        if (entry.expiresAt <= now) {
          ipLocationCache.delete(k);
        }
      }
      if (ipLocationCache.size >= IP_LOCATION_CACHE_MAX) {
        const oldestKey = ipLocationCache.keys().next().value;
        if (oldestKey) ipLocationCache.delete(oldestKey);
      }
    }

    ipLocationCache.set(cleanIp, {
      location,
      expiresAt: Date.now() + IP_LOCATION_CACHE_TTL_MS,
    });

    return location;
  }

  /**
   * Clears in-memory IP location observations (for deterministic tests).
   */
  static clearLocationCache(): void {
    ipLocationCache.clear();
  }

  /**
   * Resolves IP geolocation strictly from verified edge-proxy headers or cached
   * verified observations. Never fabricates random coordinates from IP hashes.
   */
  static getIpLocation(ip: string, geoHint?: GeoHeaderHint): IpLocation {
    const cleanIp = (ip || "").trim().replace(/^::ffff:/i, "");
    if (!cleanIp || isPrivateOrLocalIp(cleanIp)) {
      return {
        lat: null,
        lon: null,
        city: "Local Network",
        country: "LOCAL",
        source: "local",
      };
    }

    if (geoHint && isValidCoordinate(geoHint.lat, geoHint.lon)) {
      const recorded = this.recordIpLocation(cleanIp, geoHint);
      if (recorded) return recorded;
    }

    const cached = ipLocationCache.get(cleanIp);
    if (cached && cached.expiresAt > Date.now()) {
      return { ...cached.location, source: "cache" };
    }

    return {
      lat: null,
      lon: null,
      city: (geoHint?.city || "Unknown").trim() || "Unknown",
      country: (geoHint?.country || "UNKNOWN").trim().toUpperCase() || "UNKNOWN",
      source: "unknown",
    };
  }

  /**
   * Calculates Haversine distance in kilometers between two GPS coordinates.
   */
  static calculateDistanceKm(lat1: number, lon1: number, lat2: number, lon2: number): number {
    const R = 6371; // Earth's radius in km
    const dLat = ((lat2 - lat1) * Math.PI) / 180;
    const dLon = ((lon2 - lon1) * Math.PI) / 180;

    const a =
      Math.sin(dLat / 2) * Math.sin(dLat / 2) +
      Math.cos((lat1 * Math.PI) / 180) *
        Math.cos((lat2 * Math.PI) / 180) *
        Math.sin(dLon / 2) *
        Math.sin(dLon / 2);

    const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
    return R * c;
  }

  /**
   * Runs session threat analysis on a new login attempt.
   * Impossible travel is evaluated ONLY when both previous and current IPs have
   * verified real coordinates (preventing false positives from CGNAT / mobile ISP hops).
   */
  static async evaluateLoginSession(
    userId: string,
    currentIp: string,
    userAgent: string,
    acceptLanguage: string = "",
    geoHint?: GeoHeaderHint
  ): Promise<{
    impossibleTravelDetected: boolean;
    isNewDevice: boolean;
    concurrentSessionsCount: number;
  }> {
    // Compare using userAgent-only fingerprint so it matches persisted user_sessions.userAgent consistently
    const uaFingerprint = this.generateFingerprint(userAgent, "");
    const detailedFingerprint = this.generateFingerprint(userAgent, acceptLanguage);
    const currentLoc = this.getIpLocation(currentIp, geoHint);

    // 1. Fetch active sessions for the user to compare contexts
    const activeSessions = await db
      .select()
      .from(userSessions)
      .where(and(eq(userSessions.userId, userId), eq(userSessions.isRevoked, false)))
      .orderBy(desc(userSessions.createdAt));

    let impossibleTravelDetected = false;
    let isNewDevice = true;

    if (activeSessions.length > 0) {
      const lastSession = activeSessions[0];

      const previousFingerprints = activeSessions.map((s) =>
        this.generateFingerprint(s.userAgent || "", "")
      );
      if (previousFingerprints.includes(uaFingerprint)) {
        isNewDevice = false;
      }

      // Check for Impossible Travel ONLY when both endpoints have verified GPS coordinates
      if (
        lastSession.ipAddress &&
        lastSession.ipAddress !== currentIp &&
        currentLoc.lat !== null &&
        currentLoc.lon !== null
      ) {
        const lastLoc = this.getIpLocation(lastSession.ipAddress);
        if (lastLoc.lat !== null && lastLoc.lon !== null) {
          const distanceKm = this.calculateDistanceKm(
            lastLoc.lat,
            lastLoc.lon,
            currentLoc.lat,
            currentLoc.lon
          );

          const timeDiffHours =
            (Date.now() - new Date(lastSession.createdAt).getTime()) / (1000 * 60 * 60);

          // Commercial jet cruise is ~850 km/h; require > 900 km/h AND > 250 km distance
          // so regional carrier-grade NAT hops (e.g. mobile data <-> broadband) never false-alarm.
          if (timeDiffHours > 0) {
            const speedRequired = distanceKm / timeDiffHours;
            if (speedRequired > 900 && distanceKm > 250) {
              impossibleTravelDetected = true;

              await auditLedgerService.logEvent({
                actorId: userId,
                entityType: "USER",
                entityId: userId,
                action: "AUTH_IMPOSSIBLE_TRAVEL_DETECTED",
                payload: {
                  previousIp: lastSession.ipAddress,
                  currentIp,
                  previousCity: lastLoc.city,
                  previousCountry: lastLoc.country,
                  currentCity: currentLoc.city,
                  currentCountry: currentLoc.country,
                  distanceKm: Math.round(distanceKm),
                  timeDifferenceHours: Number(timeDiffHours.toFixed(2)),
                  velocityKmh: Math.round(speedRequired),
                },
              });

              logger.error(
                { userId, distanceKm, timeDiffHours, speedRequired },
                "IMPOSSIBLE TRAVEL SUSPICIOUS ACTIVITY ALERT TRIGGERED"
              );
            }
          }
        }
      }
    }

    if (isNewDevice) {
      await auditLedgerService.logEvent({
        actorId: userId,
        entityType: "USER",
        entityId: userId,
        action: "AUTH_NEW_DEVICE_ALERT",
        payload: {
          ipAddress: currentIp,
          city: currentLoc.city,
          country: currentLoc.country,
          userAgent,
          deviceFingerprint: detailedFingerprint,
        },
      });
      logger.info({ userId, fingerprint: detailedFingerprint }, "New login device fingerprint verified");
    }

    if (activeSessions.length >= 3) {
      await auditLedgerService.logEvent({
        actorId: userId,
        entityType: "USER",
        entityId: userId,
        action: "AUTH_CONCURRENT_SESSIONS_WARNING",
        payload: {
          currentActiveSessions: activeSessions.length,
          ipAddress: currentIp,
        },
      });
      logger.warn(
        { userId, count: activeSessions.length },
        "Concurrent active sessions warning issued"
      );
    }

    return {
      impossibleTravelDetected,
      isNewDevice,
      concurrentSessionsCount: activeSessions.length,
    };
  }
}

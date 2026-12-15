import { describe, it, expect, afterEach } from "vitest";
import request from "supertest";
import { app } from "../app.js";

/**
 * API docs exposure policy:
 * - Swagger UI (/api/v1/docs) and the OpenAPI spec (/api/v1/openapi.json)
 *   are developer tooling and must NOT be publicly reachable when
 *   NODE_ENV=production (they reveal the full endpoint surface).
 * - In non-production environments they remain available.
 */
describe("API docs exposure gating", () => {
  const originalNodeEnv = process.env.NODE_ENV;

  afterEach(() => {
    process.env.NODE_ENV = originalNodeEnv;
  });

  it("hides openapi.json and Swagger UI when NODE_ENV=production", async () => {
    process.env.NODE_ENV = "production";

    const specRes = await request(app).get("/api/v1/openapi.json");
    expect(specRes.status).toBe(404);
    expect(specRes.body).toEqual({ error: "Not found" });

    const uiRes = await request(app).get("/api/v1/docs");
    expect(uiRes.status).toBe(404);
  });

  it("serves openapi.json in non-production environments", async () => {
    process.env.NODE_ENV = "test";

    const res = await request(app).get("/api/v1/openapi.json");
    expect(res.status).toBe(200);
    expect(res.body).toHaveProperty("openapi");
    expect(res.body).toHaveProperty("paths");
  });
});

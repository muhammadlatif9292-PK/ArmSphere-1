import fs from "node:fs";
import http from "node:http";
import path from "node:path";
import { pathToFileURL } from "node:url";

const root = process.cwd();
const bundlePath = path.resolve(root, "api/index.js");
const liveDb = process.argv.includes("--live-db");

if (!fs.existsSync(bundlePath)) {
  console.error(`FAIL: Missing generated serverless bundle at ${bundlePath}`);
  process.exit(1);
}

const source = fs.readFileSync(bundlePath, "utf8");
const requiredMarkers = [
  "/launch-interest",
  "/api/v1/launch-interest",
  "submitLaunchInterest",
  "getLaunchInterestCount",
  "adminListLaunchInterest",
  "adminExportLaunchInterestCsv",
  "WAITLIST_FLOW_DEPRECATED",
  "grantLaunchWaveForNewUserIfEligible",
  "normalizeOrganizationSocialLinks",
  "launch_interest_submissions",
];

const missing = requiredMarkers.filter((marker) => !source.includes(marker));
if (missing.length > 0) {
  console.error(`FAIL: api/index.js is missing required markers: ${missing.join(", ")}`);
  process.exit(1);
}

const mod = await import(pathToFileURL(bundlePath).href);
const app = mod.default ?? mod.app;
if (typeof app !== "function") {
  console.error("FAIL: api/index.js does not export an Express application handler.");
  process.exit(1);
}

console.log(`PASS: api/index.js (${(fs.statSync(bundlePath).size / 1024 / 1024).toFixed(2)} MB) contains all ${requiredMarkers.length} required markers and exports Express handler.`);

if (!liveDb) {
  process.exit(0);
}

// Live DB smoke verification against the ACTUAL built Vercel serverless bundle.
const server = http.createServer(app);
await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
const { port } = server.address();
const base = `http://127.0.0.1:${port}`;
const tag = Date.now();
const testEmail = `bundle_smoke_${tag}@armsphere.test`;

async function req(method, urlPath, body) {
  const res = await fetch(`${base}${urlPath}`, {
    method,
    headers: body ? { "Content-Type": "application/json", Accept: "application/json" } : { Accept: "application/json" },
    body: body ? JSON.stringify(body) : undefined,
  });
  let json = null;
  try {
    json = await res.json();
  } catch {
    json = null;
  }
  return { status: res.status, headers: res.headers, json };
}

try {
  const health = await req("GET", "/health");
  if (health.status !== 200) throw new Error(`/health expected 200, got ${health.status}`);

  const orgs = await req("GET", "/api/organizations");
  if (orgs.status !== 200) throw new Error(`/api/organizations expected 200, got ${orgs.status}`);

  const join1 = await req("POST", "/api/v1/launch-interest", { email: `  ${testEmail.toUpperCase()}  ` });
  if (join1.status !== 202 || join1.json?.data?.status !== "recorded") {
    throw new Error(`POST /api/v1/launch-interest expected 202 recorded, got ${join1.status}`);
  }

  const joinDup = await req("POST", "/api/v1/launch-interest", { email: testEmail });
  if (joinDup.status !== 202 || joinDup.json?.data?.status !== "recorded") {
    throw new Error(`Duplicate POST /api/v1/launch-interest expected 202 recorded, got ${joinDup.status}`);
  }

  const honeypot = await req("POST", "/api/v1/launch-interest", {
    email: `bot_${tag}@armsphere.test`,
    website: "https://spam.example",
  });
  if (honeypot.status !== 202) throw new Error(`Honeypot POST expected 202, got ${honeypot.status}`);

  const count = await req("GET", "/api/v1/launch-interest/count");
  if (
    count.status !== 200 ||
    count.json?.data?.approximate !== true ||
    count.json?.data?.threshold !== 5 ||
    typeof count.json?.data?.count !== "number" ||
    count.json.data.count % 5 !== 0
  ) {
    throw new Error(`GET /api/v1/launch-interest/count unexpected payload: ${count.status} ${JSON.stringify(count.json)}`);
  }
  const cacheControl = count.headers.get("cache-control") || "";
  if (!cacheControl.includes("max-age=900")) {
    throw new Error(`GET /api/v1/launch-interest/count missing 15m cache header: ${cacheControl}`);
  }

  const adminList = await req("GET", "/api/v1/admin/launch-interest");
  if (adminList.status !== 401) throw new Error(`Unauth admin list expected 401, got ${adminList.status}`);

  const adminExport = await req("GET", "/api/v1/admin/launch-interest/export");
  if (adminExport.status !== 401) throw new Error(`Unauth admin export expected 401, got ${adminExport.status}`);

  const legacyJoin = await req("POST", "/api/v1/waitlist", { email: testEmail });
  if (legacyJoin.status !== 410) throw new Error(`Legacy POST /api/v1/waitlist expected 410, got ${legacyJoin.status}`);

  const legacyVerify = await req("GET", "/api/v1/waitlist/verify?token=abc");
  if (legacyVerify.status !== 410) throw new Error(`Legacy GET /api/v1/waitlist/verify expected 410, got ${legacyVerify.status}`);

  // Legacy /waitlist/claim was an authenticated route so CSRF protection still rejects unauthenticated POSTs with 403.
  const legacyClaim = await req("POST", "/api/v1/waitlist/claim", { claimToken: "abc" });
  if (legacyClaim.status !== 403) throw new Error(`Legacy unauth POST /api/v1/waitlist/claim expected 403 CSRF guard, got ${legacyClaim.status}`);

  console.log("PASS: Live api/index.js HTTP verification succeeded across health, organizations, launch-interest, approximate count + 15m cache, admin 401 guards, legacy 410 routes, and CSRF 403 guard.");
} finally {
  // Clean up disposable staging row created by smoke test.
  if (process.env.DATABASE_URL) {
    const pg = await import("pg");
    const client = new pg.default.Client({ connectionString: process.env.DATABASE_URL });
    await client.connect();
    await client.query("DELETE FROM launch_interest_submissions WHERE email = $1", [testEmail]);
    await client.end();
  }
  await new Promise((resolve) => server.close(resolve));
}

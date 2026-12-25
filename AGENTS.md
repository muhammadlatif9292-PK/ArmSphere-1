# ArmSphere — Agent Guide

Read this first. It contains everything an agent needs to work in this repo safely and correctly.

## What this is

ArmSphere is a competitive armwrestling ecosystem: Flutter mobile app + public website + Express API + Neon Postgres. Monorepo.

## Architecture (verified — do not re-audit blindly)

| Layer | Path | Stack |
|---|---|---|
| Public website (cinematic Launch Hub) | `apps/admin-web/` + root `index.html` | React 19 + Vite + Tailwind, built by root `vite build` (`publicDir: false` — excludes `public/assets/aistudio/`). Single-page scroll-driven brand film, NOT an app-feature showcase |
| API (bundled for serverless) | `apps/api/` → `api/index.js` | Express + TypeScript, esbuild bundle (`npm run build:api:bundle`) |
| Database schema | `packages/db-schema/index.ts` | Drizzle ORM, single file, ~60 `pgTable`s, Neon Postgres via `DATABASE_URL` (`.env.neon`) |
| Mobile app | `apps/mobile/` | Flutter + Riverpod. **Only 2 themes**: `classicArena` ("Original Titanium Luxe", standard) and `forgedMythic` ("Warm Mythic Edition" / marketed "Forged Mythic", premium) |
| Flutter Web workflow | `apps/mobile/web/` + `.github/workflows/flutter-web-preview.yml` | Separate GitHub Pages build/deploy on push to `main`. Untouched and separate from the public Launch Hub |
| Email | `apps/api/src/services/emailDelivery.ts` | Resend (`RESEND_API_KEY`) or SendGrid; fails closed in prod; has test-capture hook |
| Storage | `apps/api/src/config/b2.ts`, `services/storage.ts` | Backblaze B2 (media only) |
| Admin | `apps/api/src/routes/admin.ts` + `apps/mobile/lib/features/admin/` | in-app admin console + admin API. **No separate admin web app** |

**Dead infrastructure — ignore:** Netlify (`netlify.toml`, `netlify/functions/`, `apps/admin-web` Netlify deploys). Vercel is the only host. `vercel.json` rewrites non-static routes to `/api/index.js`.

## Environment constraints (IMPORTANT)

- **No local Flutter/Dart SDK.** All Flutter verification happens in GitHub Actions only. Do not claim `flutter analyze`/`flutter test` results you didn't run — they must run in CI.
- Node/npm workspace commands DO work locally: `npm run build`, `npm test`, `npm run lint`, per-workspace scripts in `apps/api/package.json`, `apps/admin-web/package.json`.
- No production/staging DB credentials assumed; real-Postgres proof runs in CI ("Isolated Staging & Real PostgreSQL CI").

## Git / PR workflow

- Branch from up-to-date `origin/main`. Never push to `main` directly.
- Open a PR; repo uses merge commits ("Merge pull request #N").
- Required green checks: **Flutter Analyze & Lint** (includes full widget test suite), **Android Release Build Verification** (produces the `armsphere-ci-verification-apk` CI verification artifact; never used directly for public release), backend tests, staging Postgres proof, CodeQL. Netlify check failures are pre-existing noise — ignore them.
- Official Android APK releases run strictly through the manual draft-only workflow `.github/workflows/release-android-apk.yml` (see `docs/android-release-procedure.md`).
- Do not commit/push/open PRs/deploy without explicit owner approval per phase.

## Current state

- **Active project: Launch Hub** —
  - **Public website scope:** single-page, dark-mythic, scroll-controlled **React/Vite cinematic Launch Hub** ending in the simple one-field **Launch Interest List** with an honest live aggregate counter (pre-launch) or approved signed Android APK Download Centre (post-launch). **Not** a Flutter Web preview, app-feature showcase, web login, or web admin panel.
  - **Simplified launch strategy (supersedes Founder 50 / Resend waitlist verification):**
    - Public Hub launches before the Flutter app with **one email field**, **no account creation**, **no password**, **no email verification / Resend dependency**, and a public aggregate count (`GET /api/v1/launch-interest/count` — unique normalized emails, zero PII).
    - **No Founder 50 or 100-user cap**, no numbered Founder positions, no claim tokens.
    - Everyone who creates an ArmSphere app account during `[launch_at_utc, launch_at_utc + launch_window_days)` (initial default `30` days, owner-configurable, while campaign is `enabled = true`) receives permanent `forged_mythic` entitlement automatically. Hub submission alone grants nothing.
    - Private owner access to submitted emails lives strictly under existing authenticated admin API routes (`GET /admin/launch-interest`, `GET /admin/launch-interest/export`).
    - Public APK downloads stay disabled (`release.json` `{ "available": false, "channel": "production" }`) and `launch_at_utc` stays `NULL` until owner approval.
  - **Authoritative docs:**
    - `docs/launch-hub-plan-v0.4.md` — backend/DB history & security invariants (old `/preview`, feature-showcase, Founder 50, and email-verification waitlist instructions are superseded).
    - `docs/launch-hub-addendum-v0.5.md` — cinematic public website presentation and scope (Founder 50 copy superseded by the simplified interest list).
    - `docs/android-release-procedure.md` — official signed APK release procedure, verification, and rollback.
- **Merged milestones (on `main`):**
  - Phases **A** (waitlist backend), **B** (Flutter theme entitlements), **C1** (cinematic shell), **C2** (fail-closed waitlist API UI), **C3** (image refinement & motion polish), **C3.1** (forced-colors accessibility fallback), and **D1.1** (Download Centre, static release metadata validator, and draft-only `release-android-apk.yml` pipeline) are merged.
  - **D1.2** post-merge release readiness audit is complete.
  - **D1.3** is maintenance housekeeping (documentation alignment, `armsphere-ci-verification-apk` artifact rename, Gradle comment accuracy, and pre-publication device checklist).
- **Outstanding before launch:**
  - **D1.4** owner-controlled signing & GitHub release setup remains outstanding: confirm offline encrypted keystore backup, pin `EXPECTED_SIGNING_CERT_SHA256`, create protected `production-release` GitHub Environment with required reviewer and `main` branch restriction, consider `main` branch protection, build the first real official draft APK, and complete physical-device fresh + in-place upgrade verification.
  - Public waitlist remains disabled (`VITE_WAITLIST_FORM_ENABLED` defaults to `false`; `release.json` remains `{ "available": false, "channel": "production" }`) until Resend is configured/verified and the owner approves launch.
- **Locked decisions:** launch = "Coming soon" (`launch_at_utc` NULL, no countdown); **no numeric cap** (Founder 50/100 retired); early-launch period = initially 30 days post-launch (owner-configurable via `launch_window_days`), permanent `forged_mythic`; only 2 themes (`classicArena` / `forgedMythic`); existing accounts remain owner test accounts (manual `admin_grant`); APK via GitHub Releases (APK only, zero AAB); Hub interest list does **not** require Resend or email verification.
- **Flutter Web separation:** `.github/workflows/flutter-web-preview.yml` (GitHub Pages) remains untouched and separate from the Launch Hub. Any `/preview` URL decision is deferred.
- **Media hygiene:** root `vite.config.ts` sets `publicDir: false` so `public/assets/aistudio/` (119.94 MB internal working artifacts) is never copied into `dist/`, without deleting or modifying those files.

## Hard rules

- Extend existing systems; never create a second auth, mailer, admin system, or DB.
- Never trust client-supplied cohort/entitlement/theme flags — server is authoritative.
- Theme entitlements are cosmetic only — never affect rankings, verification, match eligibility, QR security, moderation, payments.
- No fabricated users, testimonials, partners, counts, launch dates, or countdowns.
- No secrets in source/logs/chat. Never print env values.
- Smallest coherent diff; follow existing conventions; don't fix unrelated failures.
- If worktree is dirty with user changes: stop, don't reset/stash/overwrite.
- Report honestly: mark unverifiable checks NOT RUN / BLOCKED, never claim unrun tests passed.

## Working style for this repo

1. Read the relevant files before editing; match existing patterns (Drizzle schema style, Express route/controller/service layout, Riverpod providers, widget test conventions).
2. Backend changes need Vitest tests (`apps/api/src/tests/`) + staging Postgres proof.
3. Flutter changes need widget tests (`apps/mobile/test/`) — CI is the verifier.
4. Web changes (`apps/admin-web`) need build + route checks; watch Vercel catch-all routing in `vercel.json`.
5. One phase at a time per the plan's delivery sequence (A→F); stop and report after each.

<!-- entire-agent:begin -->
Read .entire/agent-guide.md for this repository's workflow, source inspection, and verification guidance.
@.entire/agent-guide.md
<!-- entire-agent:end -->

## Multi-Agent Shared Memory & Entry Points

- **Shared memory:** If `entire` is on `PATH`, run `entire brain brief "<task>" --json` and `entire brain recall "<topic>" --json` before starting, and save durable decisions/gotchas with `entire brain remember "<fact>" --path <category.sub.type> --json` (never secrets or tokens).
- **Cloud / no-Entire fallback** (e.g., Devin, AI Studio, Copilot cloud): orient from `git log -n 10 --oneline`, this `AGENTS.md`, `docs/launch-hub-plan-v0.4.md`, and `docs/launch-hub-addendum-v0.5.md`.
- **Public-repo safety:** `ArmSphere-1` is **PUBLIC**. Keep `push_sessions: false` and `telemetry: false` in `.entire/settings.json` — never auto-push raw agent transcripts to GitHub.
- **Agent wiring** (all pointers defer to this file + `.entire/agent-guide.md`):
  - **Antigravity:** `AGENTS.md` + `.agents/hooks.json`
  - **Claude Code:** `CLAUDE.md` + `.claude/settings.json`
  - **GitHub Copilot (IDE/CLI/cloud):** `.github/copilot-instructions.md` + `.github/hooks/entire.json`
  - **OpenCode:** `AGENTS.md` + `.opencode/plugin/entire.ts`
  - **Devin & Mistral Vibe:** native `AGENTS.md` (in Mistral Vibe, trust the folder via `vibe --trust` or prompt)
  - **Trae:** `.trae/rules/project_rules.md` (`alwaysApply: true`)
  - **Kiro:** `.kiro/steering/armsphere.md` (`inclusion: always`)
- **Handoff rule:** Before stopping after any substantive phase, update this repo's Entire Brain memory (`entire brain remember`) and leave a concise summary of verified vs NOT RUN checks (branch, commit SHA, PR/CI status).

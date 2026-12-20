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
- Required green checks: **Flutter Analyze & Lint** (includes full widget test suite), **Android Release Build Verification** (produces signed `app-release.apk` artifact), backend tests, staging Postgres proof, CodeQL. Netlify check failures are pre-existing noise — ignore them.
- Do not commit/push/open PRs/deploy without explicit owner approval per phase.

## Current state

- `main` base HEAD: `8ba2cad` (PR #116 Phase A waitlist backend merged `6a64116`, PR #117 Phase B Flutter theme entitlements merged `8c01dc0`, plus subsequent owner API/mobile pushes).
- **Active project: Launch Hub** —
  - `docs/launch-hub-plan-v0.4.md` remains authoritative for backend, waitlist, cohort, theme-entitlement, security, and release invariants.
  - `docs/launch-hub-addendum-v0.5.md` supersedes public website presentation/scope: one dark-mythic, scroll-controlled **React/Vite cinematic brand film** ending in the Founding List (pre-launch) or approved signed APK download (post-launch). **Not** a Flutter Web preview, app-feature showcase, web login, or web admin panel.
- **Current branch:** `feat/launch-hub-phase-c1-cinematic` (local, uncommitted C1 cinematic shell with original placeholder concept stills — awaiting owner visual & commit approval).
- **Locked decisions:** launch = "Coming soon" (`launch_at_utc` NULL, no countdown); Founder cap **50**; Launch Wave = first 30 days post-launch, permanent `forged_mythic`; existing accounts are owner test accounts only (no grandfathering — grant via `admin_grant`); APK via GitHub Releases; email = Resend (key NOT yet configured — waitlist stays disabled until it is).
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

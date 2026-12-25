# ArmSphere Cinematic Launch Hub — Scope & Implementation Addendum v0.5

> **Strategy update (superseded cohort/waitlist sections):** The owner has simplified pre-launch registration and theme entitlements:
> - The public Hub uses a **one-field interest list** (`POST /api/v1/launch-interest`, no password, no account creation, no email verification / Resend dependency) plus a **privacy-preserving approximate counter** (`GET /api/v1/launch-interest/count`, rounded down to increments of 5 as `X+` / `< 5`, cached 15 minutes, zero PII).
> - **Founder 50 / 100 caps, numbered Founder positions, and waitlist claim tokens are retired.**
> - Everyone who creates an ArmSphere app account within `launch_at_utc <= account_created_at < launch_at_utc + launch_window_days` (default `30` days, owner-configurable, campaign `enabled = true`) receives permanent `forged_mythic`. Hub interest submission alone grants nothing.
> - **Owner access & future launch announcement:** Private exact totals, email list, and formula-safe CSV export are restricted to `SYSTEM_ADMIN` (`GET /api/v1/admin/launch-interest`, `GET /api/v1/admin/launch-interest/export`, and the **Launch Interest** sheet inside the Flutter Admin Console). No emails are sent automatically yet; when the official app launch is approved, the owner exports the CSV and sends the single requested availability announcement using a verified email provider (e.g., Resend).
> - Cinematic 6-beat direction, `publicDir: false`, two themes only, and fail-closed `release.json` remain unchanged.

**Date:** 20 December 2026  
**Status:** Owner-directed product-scope correction for Phase C and later Launch Hub work.  
**Controlling project brief:** `ARMSPHERE_CONTEXT_AND_LAUNCH_PLAN_v0.4.md`  
**Prompt pack being amended:** `ARMSPHERE_LAUNCH_HUB_AI_STUDIO_IMPLEMENTATION_PROMPTS_v1.0.md`

> This addendum changes the public website's presentation and removes the public Flutter Web preview from the Launch Hub scope. It does not replace v0.4's backend, waitlist, entitlement, theme, security, or release requirements. Where this addendum changes Phase C or the public `/preview` proposal, this addendum takes precedence.

---

## 1. Owner's clarified product direction

The ArmSphere public website is **not** an app preview, product dashboard, feature catalogue, or second web application.

It is a **single-page cinematic launch experience**: a premium, dark-mythic, scroll-controlled brand film in which the visitor's scrolling advances one continuous visual story. The page introduces the feeling and identity of ArmSphere through armwrestling itself, then ends with the appropriate pre-launch or post-launch action.

### Explicitly out of scope for the public page

- No Flutter Web app embedded in the site.
- No app screenshots, screen recordings, feature cards, feature lists, dashboard mockups, or detailed explanations of app functionality.
- No web login or duplicate account system. Users authenticate in the Flutter app.
- No new web admin panel. Waitlist administration remains in the existing Flutter admin console and existing backend admin API.
- No fabricated testimonials, athlete endorsements, partner logos, competition records, user counts, countdown, or remaining-slot counters.
- No new theme catalogue. Continue using only `classicArena` / `Original Titanium Luxe` and `forgedMythic` / `Warm Mythic Edition` (marketed as Forged Mythic).

The site's job is to create recognition, emotion, trust, and a clear next step—not to explain the entire application.

---

## 2. Verified repository position and architecture

Repository: `muhammadlatif9292-PK/ArmSphere-1`.

At the time of this addendum, GitHub reports both Launch Hub backend Phase A PR #116 and Flutter theme-entitlement Phase B PR #117 as merged into `main`:

- https://github.com/muhammadlatif9292-PK/ArmSphere-1/pull/116
- https://github.com/muhammadlatif9292-PK/ArmSphere-1/pull/117

The following current-source facts were checked against the repository:

- Root `index.html` loads `/apps/admin-web/src/main.tsx`.
- `apps/admin-web/src/App.tsx` is still a minimal ArmSphere title stub; it is the starting point for the public cinematic site.
- `apps/admin-web` is a React 19 + Vite + Tailwind workspace. The Vite output directory is root `dist`.
- Root `package.json` owns the monorepo workspaces and the root build pipeline. Do not create another React app or move the workspace without a demonstrated need.
- `vercel.json` currently rewrites `/(.*)` to `/api/index.js`. The same Vercel project serves the public static site and routes API requests to the existing Express API. Preserve API behavior.
- `.github/workflows/flutter-web-preview.yml` separately builds Flutter Web and deploys it to GitHub Pages on pushes to `main`.
- Flutter Web is not required by the public Launch Hub. It is a separate browser build/test surface.
- Flutter admin screens remain inside `apps/mobile/lib/features/admin/`; there is no separate admin web console to build.

### Hosting decision for this scope

Use the **existing repository, existing Vercel project, and existing public domain** for the Launch Hub. Rebuild the current React/Vite stub in place. Do not create a second Vercel project, second API, second database, or second admin app unless a measured deployment constraint makes that unavoidable and the owner approves it.

Keep the existing GitHub Pages Flutter Web workflow unchanged for now. Do not add a public `/preview/` route to the Launch Hub, do not wire Flutter Web into Vercel, and do not delete/disable the GitHub Pages workflow as part of Phase C. That workflow can remain a separate preview/testing destination until the owner explicitly decides whether it is still useful.

### Vercel routing requirement

The current catch-all rewrite must be treated as a critical integration boundary. The implementation must prove that:

1. `/` and the Vite-generated static assets load as the cinematic website.
2. Existing API paths continue to reach the bundled Express API.
3. The waitlist form can call the existing same-origin API successfully.
4. Any optional `/privacy` page or `/download` alias does not intercept API routes.
5. Direct URL navigation and refresh work for every route actually introduced.

Do not casually replace the catch-all rewrite. Inspect Vercel's actual project/build settings and use a preview deployment to verify static-file precedence and API routing before production changes.

---

## 3. Hosting cost and media-delivery model

### Public website

The Launch Hub is a static React/Vite frontend with a small API-backed waitlist form. It does not need a continuously running server of its own. Vercel can build and serve the static frontend while the existing Express API continues handling waitlist/auth/backend endpoints.

Vercel's published Hobby tier is free and currently lists 100 GB Fast Data Transfer and 1,000,000 CDN requests per month. However, Vercel's Terms restrict Hobby use to personal or non-commercial use. ArmSphere is intended to become a public product, so do not assume the Hobby tier is permitted for the commercial product launch merely because its usage fits the free quotas. The owner must check the account's current plan and intended commercial status; plan for Vercel Pro if the launch is commercial. Pricing and terms can change.

Official references:
- https://vercel.com/docs/plans/hobby
- https://vercel.com/legal/terms
- https://vercel.com/pricing
- https://vercel.com/docs/limits/fair-use-guidelines

### Cinematic media

Do not place a large hero video in the Express function, database, Git history, or API bundle. Do not make Vercel the general-purpose media host for a frequently requested video asset.

The repository already integrates Backblaze B2 for application media. First inspect the existing B2 configuration and deployment constraints. Keep in mind that the public Launch Wave auto-grant hook is already present in `apps/api/src/services/auth.ts` and `apps/api/src/services/waitlist.ts`; do not reimplement it in the site. Prefer a **separate public launch-media bucket or an explicitly isolated public namespace** so the public film never shares access rules with private athlete documents, verification images, or other user media. Use a CDN-compatible public delivery path and immutable/versioned filenames.

Cloudflare R2 is a possible alternative if B2 public delivery is not practical: its current Standard free tier lists 10 GB-month storage, 1 million Class A requests, 10 million Class B requests, and free egress. Do not add R2 simply for novelty; compare setup and operating cost with the already-integrated B2 path first.

Official references:
- https://www.backblaze.com/cloud-storage/pricing
- https://developers.cloudflare.com/r2/pricing/

### Media performance requirements

- Use one carefully produced, short hero film, not a library of multiple background videos.
- Store the actual video outside the application bundle and outside Git.
- Provide a poster image so the opening is immediate while video metadata loads.
- Provide a compact mobile rendition and a desktop rendition if needed; don't force a wide high-bitrate video onto mobile.
- Use efficient web video encoding and verify actual transfer size, decode performance, and seeking on Android Chrome and desktop browsers.
- Load the film progressively/lazily; do not make the entire page wait for a large video download.
- The video must not autoplay with sound. Default to muted; an explicit sound control may enable the referee's “Ready? Go!” cue after user interaction.
- Respect `prefers-reduced-motion`, data-saving preferences where available, low-power devices, touch input, and keyboard navigation. Provide a static/fade-based fallback that still tells the story.
- Never hijack or disable native scrolling. The cinematic timeline should respond to ordinary wheel, touch, keyboard, and trackpad scrolling.

---

## 4. Creative direction — “The Table Is Set”

### Core feeling

Premium sports cinema meets Forged Mythic visual identity: dark, disciplined, atmospheric, powerful, emotional, and believable. It should feel like an international sports-film opening, not a fantasy game lobby or a conventional SaaS landing page.

### Visual language

- Foundation: near-black, obsidian, charcoal, and deep graphite.
- Highlights: restrained warm amber/forged gold and titanium/silver reflections.
- Optional accent: very restrained deep crimson for tension or a decisive moment.
- Atmosphere: controlled chalk dust, subtle particles, real arena haze, tight rim lighting, shallow depth of field, metallic highlights, and deliberate negative space.
- Typography: strong editorial display typography for the few cinematic statements; clean readable body type for the waitlist and legal details. Reuse existing brand typography/tokens where appropriate instead of creating a second visual language.
- Avoid excessive flames, dragons, fantasy characters, random sparks, glowing borders, fake HUD panels, fake app screens, and constant motion. The sport and the human hands are the hero.

### Scroll-controlled storyboard

Treat the page as one long, natural scroll journey with a viewport-sized cinematic stage pinned while the film and text moments advance. It is still a scrollable webpage; it should only feel like one living canvas while the sequence plays.

1. **Silence / anticipation — “THE TABLE IS SET.”** Start almost black. A narrow warm light reveals the table, pads, chalk, and two athletes preparing. The first view must render immediately from a poster frame.
2. **The grip — “EVERY MATCH STARTS WITH CONTROL.”** Macro shots: hands approaching, fingers aligning, wrists, elbows on pads, referee carefully setting the grip. Movement must be technically believable.
3. **The call — “READY… GO.”** The referee checks the grip and gives the start command. The caption appears at the exact visual beat. Optional voice cue is user-enabled, never forced.
4. **The battle — “STRENGTH. TECHNIQUE. RESPECT.”** The camera moves through controlled close-ups of hands, forearms, faces only if consent/licensing permits, table movement, strain, and counter-pressure. Keep the action readable; avoid implausible anatomy or unsafe-looking positions.
5. **The decisive moment.** Show a believable finish/pin and referee signal. Do not falsely represent a real named championship, real athlete, or actual official result unless licensed and factually accurate.
6. **The reveal — “A SPORT. A COMMUNITY. A NEW HOME.”** Let chalk/dust/light or a camera pullback transition into the ArmSphere emblem/wordmark. Move from the intimate match to a sense of a wider armwrestling community without showing app features.
7. **The invitation.** Settle into a quieter, premium Forged Mythic end frame with the launch message, early-member reward explanation, and the single primary action.

The text above is directional copy, not immutable final copy. Keep the total number of statements low. Avoid paragraphs over the film.

### Footage rights and production

Do not download, clone, imitate shot-for-shot, or edit a copyrighted international-match video for public use without written permission/license from the relevant rights holder. Editing a clip does not remove copyright requirements. Do not generate a recognizable copy of a real athlete or event without the necessary rights/consent.

Preferred practical options, in order:
1. Commission or record an original controlled armwrestling shoot with consenting athletes and a referee, using close-up framing to keep production manageable.
2. License a short section of real match footage and obtain required rights for athletes, event/broadcast footage, music, and commercial website use.
3. Use an original stylized/AI-generated fictional scene only if it can depict anatomically and technically credible armwrestling; do not present it as documentary footage of a real event.

Keep a simple asset-rights record (source, creator/rights holder, license/permission, permitted channels, attribution conditions, expiry if any) before public deployment.

---

## 5. Launch states and CTA behaviour

The cinematic page remains the same. Only the end-panel action and supporting copy change based on the authoritative campaign/release state.

### Pre-launch (`launch_at_utc = NULL`, no public launch date)

- No countdown and no invented date.
- Primary action: **Join the Founding List**.
- Explain Founder 50: first 50 unique verified pre-launch waitlist emails receive permanent `forged_mythic` entitlement and Founder identity numbered 001–050.
- Explain Launch Wave: eligible account creation/claim during the first 30 days after the official launch receives permanent `forged_mythic` entitlement and a Launch Wave badge, without a Founder number.
- Never show a fabricated remaining count. If a count is ever shown, it must come from a safe backend aggregate and must not expose email addresses or personal data.
- Because the campaign currently starts disabled and Resend is not configured in production, show an honest disabled/coming-soon state until the owner opens it and live email delivery is verified. Do not make a form appear successful if the backend fails closed.

### Post-launch

- Main action changes to **Download ArmSphere for Android**.
- Show only an approved CI-signed release artifact, its real version, release date, file size, release notes, and SHA-256 checksum.
- The first 30-day Launch Wave eligibility should be explained clearly. This is already wired in the current backend: `AuthService.register()` calls `WaitlistService.grantLaunchWaveForNewUserIfEligible()` immediately after creating a new account; that method checks the server-side launch timestamp/window and grants permanent `forged_mythic` with source `launch_wave`. The website should describe this accurately and must not implement a parallel browser-side grant.
- Do not add a web login. Existing users open/sign in through the Flutter app.
- No APK link until a release is explicitly approved and the published file is verified.

### Waitlist privacy

Collect only what the existing v0.4 waitlist model needs. Explain what the email is used for. Do not auto-publish Founder names. Public display must remain opt-in if a Founder wall is ever added.

---

## 6. Revised scope and delivery sequence

Phase A backend and Phase B Flutter entitlement work are already merged (PR #116 and PR #117). Do not repeat them or rewrite their implementation.

### C0 — Read-only Phase C reconciliation

Before coding, inspect current `main`, the merged Phase A/B code, current Vercel build settings if accessible, `vercel.json`, root build scripts, `apps/admin-web`, existing B2 public/private delivery configuration, and the GitHub Pages Flutter Web workflow. Report the exact files and routes to be changed. No edits during this step.

### C1 — Cinematic website shell (frontend only)

Rebuild the `apps/admin-web` React/Vite page into the one-page cinematic scroll experience. Use temporary locally-created poster/placeholder material only; do not copy an international match clip. No app screenshots/features, no Flutter Web preview, no login, no new admin console, no new backend schema, and no changes to theme entitlement logic. Build responsive scroll milestones, visual fallbacks, the final pre-launch end panel, waitlist form shell, and privacy link. Use the existing frontend stack unless a real technical reason requires another dependency.

Deliver preview screenshots/video capture, test results, changed-file list, and a clear statement of any placeholder media. Stop for owner visual review before integrating final match footage or deploying to production.

### C2 — Connect the final panel to the existing Phase A waitlist API

Reuse existing routes and campaign state. Do not create a second waitlist or mailer. Test pending verification, duplicate email, disabled campaign, email provider unavailable, scanner-safe verification, and service failure states. Public joining remains off until Resend and campaign settings are ready.

### C3 — Production cinematic media integration

Only after rights/ownership is confirmed, add the optimized film and poster assets through the approved public media storage path (prefer an isolated B2 public launch-media bucket/prefix if verified suitable). Validate byte-range/seek behaviour, CDN cache headers, mobile loading, scroll synchronization, reduced-motion fallback, and real bandwidth.

### D1 — Launch-state Download action

Implement the post-launch CTA state using trusted release metadata and the CI-signed APK published through GitHub Releases. This does not require `/preview/`. A `/download` alias is optional only if it adds real navigation value; the final cinematic panel remains the primary destination.

### E1 — Admin operations (later, existing Flutter admin only)

Extend the existing Flutter admin console only for operational controls genuinely needed after Phase A admin APIs are reviewed. Do not build a separate web admin app. This phase can follow the public landing page if current backend controls are sufficient for the first private rehearsal.

### F1 — Launch rehearsal

Validate campaign enable/disable, 50 Founder cap concurrency, 30-day Launch Wave boundary, permanent theme entitlement, Resend delivery, claim linking, mobile performance, rights record, APK integrity, and fail-closed behaviour. Production activation remains owner-approved.

---

## 7. Paste-ready Google AI Studio prompts

Use the v0.4 project brief and this v0.5 addendum as attached project context. Paste only one prompt at a time.

### PROMPT C0 — Read-only current-state reconciliation

```text
We are continuing ArmSphere Launch Hub implementation in the existing repository.

Read and obey:
1. ARMSPHERE_CONTEXT_AND_LAUNCH_PLAN_v0.4.md
2. ARMSPHERE_CINEMATIC_LAUNCH_HUB_ADDENDUM_v0.5.md
3. Repository AGENTS.md and docs/launch-hub-plan-v0.4.md, if present.

Important current status: Phase A waitlist backend PR #116 and Phase B Flutter theme-entitlement PR #117 are already merged. Do not rebuild either phase.

The owner has explicitly changed the website direction. It is NOT an app preview and must NOT display actual app features, screenshots, dashboards, or feature lists. It is one premium, cinematic, dark-mythic, scroll-controlled ArmSphere brand film. There is no public Flutter Web /preview route in this scope. The existing Flutter Web GitHub Pages workflow is separate and must remain untouched for now.

Perform a READ-ONLY audit only. Do not edit, format, generate, delete, commit, push, open a PR, merge, deploy, modify Vercel settings, or change workflows.

Inspect current main and report evidence for:
- Current branch/HEAD and clean/dirty working tree (where the connected environment permits).
- Phase A/B merged status and actual current source implementation.
- Root package scripts, index.html, Vite config, apps/admin-web/src/App.tsx, output directory, and Vercel routing.
- Actual Vercel project build/root/output settings if credentials/UI are available; otherwise explicitly say not accessible.
- Existing Backblaze B2 configuration and whether an isolated public media-delivery bucket/prefix/CDN is already configured. Do not expose secrets.
- .github/workflows/flutter-web-preview.yml and its GitHub Pages destination.
- Existing waitlist API states, campaign disabled state, Resend configuration checks, and CTA integration points.
- Any stale code/docs/prompts that still ask for app-feature showcase or /preview deployment.

Return: (1) verified facts with exact file paths/line numbers, (2) discrepancies from v0.4/v0.5, (3) minimum files needed for C1, (4) Vercel routing and media risks, (5) exact validation commands available in this environment, (6) what cannot be verified. Stop. No changes.
```

### PROMPT C1 — Build the cinematic front-end shell only

```text
Implement ONLY Phase C1 from ARMSPHERE_CINEMATIC_LAUNCH_HUB_ADDENDUM_v0.5.md, using v0.4 for all backend and product invariants.

PRODUCT DIRECTION (NON-NEGOTIABLE):
Build a single-page cinematic ArmSphere launch experience. It is a scroll-controlled sports-film opening, not an app preview. Do NOT show app screenshots, screen recordings, product feature cards, feature grids, dashboards, feature lists, or a Flutter Web view. Do NOT create a web login, admin panel, new app, second backend, second waitlist, or new database.

VISUAL STORY:
A viewport-sized cinematic stage advances as the visitor scrolls: near-black reveal of the table; close-up hands and referee setting the grip; the “READY… GO” beat; controlled armwrestling action; believable finish/referee signal; chalk/light transition into the ArmSphere mark; final invitation. Use very short editorial statements only. Directional copy: “THE TABLE IS SET.” / “EVERY MATCH STARTS WITH CONTROL.” / “READY… GO.” / “STRENGTH. TECHNIQUE. RESPECT.” / “A SPORT. A COMMUNITY. A NEW HOME.”

DESIGN:
Forged Mythic-inspired dark sports cinema: obsidian/graphite, restrained warm amber/forged gold, titanium reflections, optional restrained crimson, authentic table/hands, realistic lighting, deliberate negative space. Premium, elegant, current, and legible. No fantasy-game clichés, dragons, excess flames, HUD panels, fake UI, or constant gratuitous particles. Reuse existing brand typography/tokens where appropriate.

IMPLEMENTATION:
- Use the existing React 19 + Vite + Tailwind workspace at apps/admin-web. Do not rename/move the workspace.
- Keep the public site and existing Express API on the existing same-domain Vercel deployment. Do not create another Vercel project.
- Use a natural scroll experience. A pinned stage may animate based on scroll progress, but NEVER hijack/disable native scrolling.
- Prefer a small, maintainable GSAP ScrollTrigger integration only if required; reuse installed dependencies if possible and justify any new dependency.
- For C1 use an original static poster/composition or clearly marked temporary placeholder assets. Do not download, clone, or edit copyrighted international match footage. Do not fabricate real athletes, endorsements, event names, or results.
- The eventual real video will be delivered from separate approved media storage; do not commit large MP4s to Git or include them in the API bundle.
- Video/audio behaviour must be designed for muted-by-default playback; the referee audio can only be enabled by an explicit user interaction. Include a poster and graceful no-video/reduced-motion fallback.
- Must work on Android mobile Chrome, desktop browsers, keyboard navigation, prefers-reduced-motion, and low-power/data-saving situations.
- Final pre-launch panel: Join the Founding List, Founder 50 explanation, Launch Wave 30-day explanation, permanent Forged Mythic reward. No launch countdown, fake capacity number, or fake remaining slots. Campaign remains disabled/coming-soon until backend and Resend are ready.
- No public /preview route. No Flutter Web wiring. Keep GitHub Pages Flutter Web workflow unchanged.
- Do not implement post-launch APK logic in C1; build the end-panel structure so its CTA can later switch states in D1.
- Provide a minimal privacy notice route or an accessible privacy panel as needed for email capture; do not build unrelated pages.

Vercel routing is critical: current vercel.json rewrites all non-static paths to /api/index.js. Do not casually rewrite it. Confirm how static files are served before/after rewrites and preserve all existing API routes. If a change is required, keep it minimal, document exact matching/precedence, and provide tests for /, static assets, and representative API paths. Do not change the Flutter Web workflow.

WORKFLOW:
1. Confirm current branch/HEAD and working tree. Preserve unrelated existing changes.
2. Create/use a dedicated feature branch from latest main only if the environment and owner-authorized workflow permit it. Never work directly on main.
3. Make the smallest complete C1 diff.
4. Run root build, admin-web lint/typecheck/tests, and any relevant accessibility/browser tests that exist. Do not claim Flutter checks unless actually run; C1 should not touch Flutter.
5. Inspect built output and test desktop/mobile scroll behaviour. If no browser automation is available, clearly disclose and provide a manual QA script.
6. Show changed files, screenshots or recorded preview, exact test commands/results, remaining placeholders, and Vercel preview URL only if a preview deployment actually exists.

Do not commit, push, open a PR, merge, or deploy without explicit owner authorization. Stop after C1 and wait for visual review.
```

### PROMPT C2 — Connect the existing waitlist (only after C1 review)

```text
Implement ONLY Phase C2 from the v0.5 addendum. C1 visual structure has been reviewed and approved.

Reuse the existing Phase A waitlist API and current same-origin backend. First inspect the exact merged route and service contracts; do not assume request/response shapes. Do not add schema, routes, mailer, auth, or entitlement tables unless a demonstrated missing contract is reported and approved.

Connect the final pre-launch panel to the existing waitlist endpoint. Cover validating email input, pending verification, duplicate submission, campaign disabled/coming soon, email provider unavailable, API/network failure, and confirmed submission. Never display success when the backend returns fail-closed. Do not expose whether an email already belongs to an account beyond the existing anti-enumeration contract. Do not log email verification or claim tokens.

No app features/screenshots, no login, no new admin panel, no Flutter Web /preview, no change to GitHub Pages workflow, no APK workflow in this phase.

Add frontend tests for all visible states and verify the existing backend contract with tests or a safe local/staging test. Preserve same-origin CSRF/security rules. No production enablement, commit, push, PR, merge, or deploy without owner approval. Stop with evidence.
```

### PROMPT C3 — Integrate approved original/licensed film (only after rights are cleared)

```text
Implement ONLY Phase C3 from v0.5 after the owner supplies an original recording or confirms the written media licence and provides the approved asset files/URLs.

Do not search for or download a replacement international match clip. Do not clone an identifiable athlete/event. Do not use unlicensed music or broadcast audio.

Inspect the current B2 configuration and propose the safest isolated public launch-media bucket/prefix and CDN delivery path. Do not expose private media or modify verification/user-media access controls. If B2 cannot be used safely, compare the minimal Cloudflare R2 alternative and ask for approval before adding a provider.

Integrate the supplied video with poster, mobile/desktop variants if provided, muted-by-default playback, user-enabled sound, scroll-to-time synchronization, lazy/progressive loading, reduced-motion/static fallback, and robust video-load failure handling. Validate seeking/range requests, cache headers, mobile data usage, and no-scroll-jank behaviour. Do not place the MP4 in Git, the API bundle, or Vercel Functions.

No feature cards, no app preview, no new routes beyond approved privacy/download needs, and no changes to backend entitlements. No production deployment without owner approval.
```

### PROMPT D1 — Switch the final CTA to the approved APK after release

```text
Implement ONLY Phase D1 from v0.5 and v0.4. Do not publish an APK or create a GitHub Release in this task.

Inspect the current Android Release Build Verification workflow and its signed app-release.apk artifact. Implement the smallest reliable release-metadata contract for the final Launch Hub panel to show an APK download only after an explicitly approved GitHub Release exists. Display verified version, release date, notes, file size, and SHA-256. Never use debug/dev artifacts, guessed links, stale metadata, or a local APK.

Pre-launch state remains Join the Founding List / Coming Soon. Post-launch state makes Download ArmSphere for Android the primary CTA and explains Launch Wave eligibility in concise copy. No web login. The Flutter app remains the account-entry point.

Test release absent, release present, metadata unavailable, checksum mismatch, and stale-cache behaviour. Do not change the existing GitHub Pages Flutter Web workflow. Do not commit, push, open PR, merge, publish a release, or deploy without owner authorization.
```

---

## 8. Owner approvals and remaining external prerequisites

Already decided:
- Launch date remains “Coming soon”; no countdown.
- Founder cap = 50.
- Launch Wave = first 30 days after launch with a permanent Forged Mythic entitlement.
- Current accounts are owner-created test accounts; no grandfathering migration. Admin grants may be used for testing.
- Resend is the chosen production email provider, but production key/domain verification is still an owner action.
- The public site uses the existing domain/Vercel deployment.
- APK distribution uses GitHub Releases for v1.

Still required before public launch:
- Resend production key in Vercel and verified sending domain; complete real email verification test.
- Campaign enabled and launch timestamp set only when the owner chooses.
- Confirmed rights/permission for the cinematic footage and any music/voice.
- Verified Vercel plan is appropriate for ArmSphere's commercial/public launch use.
- Approved signed APK GitHub Release and checksum.
- Owner's final visual and production deployment approval.

---

## 9. External technical references checked

- Vercel Hobby plan and quotas: https://vercel.com/docs/plans/hobby
- Vercel Terms of Service (Hobby personal/non-commercial restriction): https://vercel.com/legal/terms
- Vercel pricing: https://vercel.com/pricing
- Vercel Fair Use Guidelines: https://vercel.com/docs/limits/fair-use-guidelines
- Vercel build/output configuration: https://vercel.com/docs/builds/configure-a-build
- Vercel rewrite configuration: https://vercel.com/docs/routing/rewrites
- Backblaze B2 pricing and egress: https://www.backblaze.com/cloud-storage/pricing
- Cloudflare R2 pricing: https://developers.cloudflare.com/r2/pricing/

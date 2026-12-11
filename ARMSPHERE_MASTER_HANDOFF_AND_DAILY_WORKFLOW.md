# ARMSPHERE — MASTER PROJECT HANDOFF & DAILY WORKFLOW GUIDE
**Target Audience**: Any AI assistant (Antigravity, Claude, GPT, Argon) or Developer taking over this repository.
**Last Updated**: 2026-12-11
**Current operating agreement**: Branches, commits, and CI runs change; inspect the active workspace and GitHub Actions rather than relying on stale identifiers below.

### Founder workflow boundary

- All ArmSphere product, feature, architecture, and UI/UX work is done by the founder in Google AI Studio and pushed to GitHub.
- This workspace is for stabilizing those pushed changes: diagnosing CI, analysis, tests, compilation, and release APK failures, then making only the minimal fixes required.
- Build and publish the signed release APK only. Do not create an AAB or run `appbundle`/`bundleRelease`; it is not needed and previously wasted CI resources due to runner memory pressure.
- Do not deploy APIs, apply production migrations, or change live data as part of routine build stabilization.
- Preserve existing worktree changes. Do not discard unrelated local edits without the founder's explicit direction.

---

## 🌟 1. EXECUTIVE CONTEXT & FOUNDER VISION

ArmSphere is the premier, world-class competitive arm-wrestling digital ecosystem. The Founder has poured months of dedicated effort, meticulous care, and technical collaboration across multiple frontier AI systems into this project with the help of **ALLAH**.

### Core Tenets of the Project:
1. **Zero Hallucinated Dependencies**: Never import packages not verified in `pubspec.yaml` (e.g., strictly NO `lucide_icons`).
2. **Zero Unwanted Diffs**: Never blindly overwrite screens, revert past bug fixes, or introduce regressions.
3. **Build & CI Invariants**: Never modify Android Gradle Plugin (AGP), Gradle wrappers, compileSdkVersion, or Java versions without explicit necessity.
4. **Visual Prestige (ArmSphere Design Language)**:
   - Machined Titanium specular borders: `AppTheme.machinedTitaniumDecoration()`
   - Pure Crystal Glass surfaces: `CrystalStageScaffold`, `CrystalGlassNavControls`
   - Deep Obsidian recessed wells: `AppTheme.recessedObsidianWellDecoration()`
   - 9:16 Full-Height Championship Stadium backdrops: `VoidStageScaffold` / `CrystalStageBackdrop`
   - Canonical Color Tokens: Primary Gold (`#D4AF37`), Emerald (`#10B981`), Crimson (`#EF4444`), Cyan (`#06B6D4`).

---

## 🏗️ 2. SYSTEM ARCHITECTURE SNAPSHOT

ArmSphere is structured as a monorepo:
* **Mobile Client (`apps/mobile/`)**: Flutter (Dart 3) using Riverpod for reactive state management and GoRouter for declarative routing.
* **Backend API (`apps/api/src/`)**: Node.js / TypeScript REST API built with Express, Zod validation, and Drizzle ORM. Runs on port `4000` (`http://localhost:4000/health`).
* **Shared Database Schema (`packages/db-schema/index.ts`)**: 63 PostgreSQL tables mapped with Drizzle ORM.
* **Database Migrations (`supabase/migrations/`)**: 17 versioned migrations (`0000_...` up to `0016_provincial_jurisdiction.sql`). The next migration is `0017_create_organizations_table.sql`.
* **Tunnel & External Access**: Cloudflare Tunnel (`E:\tools\cloudflared\cloudflared.exe`) running as a daemon, routing public mobile traffic securely to local port `4000` via high-availability QUIC edge nodes (`khi01` - Karachi, `sin12` - Singapore).

---

## 🔄 3. THE DAILY FOUNDER WORKFLOW (STEP-BY-STEP SOP)

This is the standard daily operating procedure whenever the founder tests the app, identifies changes, works with Google AI Studio (Argon), and brings code back into this repository:

```
┌────────────────────────────────────────────────────────────────────────┐
│                        DAILY WORKFLOW PIPELINE                         │
│                                                                        │
│  [Founder develops all product/UI changes in Google AI Studio]        │
│         │                                                              │
│         ▼                                                              │
│  [Founder pushes changes to GitHub]                                    │
│         │                                                              │
│         ▼                                                              │
│  [Inspect exact CI failures and make minimal stabilization fixes]       │
│         │                                                              │
│         ▼                                                              │
│  [Run focused checks and build signed release APK only]                │
│         │                                                              │
│         ▼                                                              │
│  [Download and test the APK]                                           │
└────────────────────────────────────────────────────────────────────────┘
```

### Detailed Execution Steps:

### Step 1: Push feature work from Google AI Studio
* The founder makes all feature, product, and UI/UX changes in Google AI Studio and pushes them to GitHub.
* Start local work only after the pushed changes or failing Actions run are identified.
* Do not recreate, expand, or redesign the feature locally; this workspace handles build and CI stabilization only.

### Step 2: Failure-Scoped Inspection
* Inspect the exact failing workflow step and the files implicated by its logs.
* Check for issues such as missing imports, truncated files, or unintended Android toolchain changes only when relevant to the failure.
* Preserve the feature behavior and UI delivered from Google AI Studio; do not broaden the task into a general product audit.

### Step 3: Focused Local Verification
Run the smallest checks that cover the observed failure. Do not run redundant builds or tests just to reconfirm unrelated paths.
```powershell
# Analyze Mobile Client when relevant
cd e:\ArmSphere\apps\mobile
flutter analyze

# Build Backend only when relevant to the reported CI failure
cd e:\ArmSphere\apps\api
npm run build
```
Both must pass with zero compilation errors.

### Step 4: Commit & Push
If committing/pushing is part of the requested stabilization, stage only the files changed for that fix. Use the active branch; never rely on a hardcoded branch name or include unrelated worktree edits.
```powershell
git add <only files changed for this stabilization fix>
git commit -m "fix(scope): concise description of build or CI fix"
git push origin HEAD
```

### Step 5: GitHub Actions CI Monitoring & Minimal Repair
* Inspect the actual workflow files under `.github/workflows` and the specific Actions run for the current pushed commit; workflow names and counts can change.
* The Android release workflow builds and uploads the APK only. Do not add an AAB build.
* Avoid rerunning completed jobs or launching duplicate builds when the existing run already provides the needed evidence.

**Repair Protocol**:
If a workflow fails:
1. Fetch the exact failed step logs for the current run.
2. Locate the failing test name and file line.
3. Apply the minimal necessary patch (do not refactor unrelated code).
4. Re-run only the necessary checks and confirm the APK artifact. Do not claim all CI is green unless every relevant workflow has been verified.

### Step 6: APK Artifact Download
Once the APK build and upload pass, download `armsphere-release-apk` from the successful Actions run and test that APK on the target Android device.

---

## 🎯 4. CURRENT ACTIVE INITIATIVE: TOURNAMENT & ORGANIZATION OVERHAUL

The initiative details below are historical product context, not a request or authorization to implement features in this workspace. The founder owns all feature and UI work in Google AI Studio.

The project is currently executing a major architectural overhaul:
**The Tournament, Organization, and Athlete Lifecycle System**.

The complete, battle-tested prompt is saved at:
📄 `C:\Users\USER\.gemini\antigravity\brain\787fd34f-045b-4d47-b1b0-454a027518a1\MASTER_ARCHITECTURAL_PROMPT_ARGON.md`

### Core Components of this Initiative:
1. **Zero-Leak Role Security**:
   - *Bug Root Cause*: In `tournament_screens.dart`, `auth.hasAnyRole(operatorRoles)` checked historical role grants in `userRoleGrants`, allowing users in `ATHLETE` mode to access the "Event Operations Console" card.
   - *Fix*: Mandate `auth.activeRole` check. Implement redirect guards in `app_router.dart` on `/tournament/:id/operations`.
2. **The "Organization" Entity**:
   - Move from individual "Organizers" to "Organizations / Promotions" (e.g., East vs West, King of the Table, WAF, IFA, National Federations).
   - New `organizations` table in Drizzle schema (`packages/db-schema/index.ts`).
   - Migration file: `supabase/migrations/0017_create_organizations_table.sql`.
   - Explore showcase card in `discover_screen.dart` + `OrganizationProfileScreen`.
   - User-facing Organization creation/submission flow.
3. **The Athlete Competition Journey**:
   - Pure competitor dossier in `TournamentDetailScreen` (zero administrative leaks).
   - Category-First visual registration grid (tap to select weight classes/arms).
   - **Athlete Event QR Passport**: Signed QR code in Passport tab (`ArmSphereStageDomain.passport`) and "My Competitions" hub.
4. **The Organization Tournament Studio & War Room**:
   - 5-Step Guided Tournament Creation Wizard in `tournament_operator_dashboard_screen.dart`.
   - 4-Tab War Room in `tournament_operations_screen.dart`:
     * **Tab 1: Rapid-Fire QR Weigh-In Desk**: Scan athlete's QR with phone camera (`mobile_scanner`), auto-verify registration, enter scale weight, submit in 5 seconds.
     * **Tab 2: Bracket Engine**: ELO auto-seeding, manual reorder, double-elimination generation with Grand Final reset match.
     * **Tab 3: Live Table Queue & Dispatcher**: Table-by-table queue, referee dispatch, "CALL TO TABLE" push notification alerts.
     * **Tab 4: Podium Ceremony & Archival**: Auto-compute Gold/Silver/Bronze, lock tournament, distribute ELO points, archive to organization history.

---

## 🛡️ 5. GOLDEN RULES & TECHNICAL LESSONS LEARNED

Keep these critical lessons pinned in memory:

| Domain | Rule / Gotcha | Why It Matters |
|---|---|---|
| **PowerShell** | Use `;` not `&&` to chain commands in PowerShell | PowerShell 5.1 throws parser errors on `&&`. |
| **Auth Roles** | Never use `auth.hasRole()` or `hasAnyRole()` to gate UI visibility | `hasRole()` checks historical `verifiedRoles`, ignoring whether the user switched into `ATHLETE` mode. Use `auth.activeRole == '...'`. |
| **DB Naming** | The table is named `events`, NOT `tournaments` | The backend uses `events` table. Flutter screens say "tournament", but Drizzle queries `events`. |
| **Widgets** | Reuse the 50+ existing tournament widgets | `apps/mobile/lib/features/tournament/widgets/` has `bracket_tree_widget.dart`, `rulebook_accordion_widget.dart`, `important_dates_timeline_widget.dart`, etc. Don't reinvent them. |
| **Camera** | Add `<uses-permission android:name="android.permission.CAMERA" />` | Required for `mobile_scanner` in Android. |
| **Riverpod** | Never declare duplicate providers | A duplicate provider declaration causes analyzer fatal errors and CI failure. |
| **ELO Sort** | Check for arm-specific ELO keys before sorting | When rendering match history or rankings, test fixtures might lack `rightArmElo`/`leftArmElo`. Always guard with fallback. |
| **API Port** | The API server listens on port `4000` | Health check is `http://localhost:4000/health`. |

---

## 🚀 6. INSTRUCTIONS FOR THE NEXT CONVERSATION

When starting a new conversation with an agent:
1. **Instruct the agent**: *"Read `ARMSPHERE_MASTER_HANDOFF_AND_DAILY_WORKFLOW.md` first. Follow our daily SOP for zip integration, diff inspection, and GitHub Actions CI verification."*
2. **Current state**: We are waiting for Argon's implementation of `MASTER_ARCHITECTURAL_PROMPT_ARGON.md` (or the resulting zip/code output).
3. **When the zip arrives**: Apply the 7-step SOP: Staging ➔ Differential analysis ➔ Local analyze ➔ Conventional commit ➔ Push ➔ 4/4 Green CI ➔ APK download.

---
name: armsphere-ci-apk-stabilization
description: Use for ArmSphere work after the user pushes Google AI Studio changes and needs CI, test, Flutter, API, Android release, or APK failures diagnosed and fixed. Keep feature and UI work in Google AI Studio and build APKs only.
---

# ArmSphere CI and APK Stabilization

## Ownership boundary

- The user does all product, feature, architecture, and UI/UX changes in Google AI Studio and pushes them to GitHub.
- In this workspace, work only on CI, analysis, test, compile, Android release APK, and closely related failures after the user's push.
- Make the smallest root-cause fix necessary to get the pushed changes validated and the APK built. Do not add features, redesign UI, refactor unrelated code, or repeat feature work from another environment unless the user explicitly changes this boundary.
- Assess database/API release impact when a pushed change includes schema, migration, API, or production configuration changes, or when the user requests a production release. These are not automatic consequences of building an APK. Never apply production migrations, deploy APIs, change live data, or configure production credentials without the user's explicit authorization.
- Preserve pre-existing worktree edits. Never reset, overwrite, stage, commit, or deploy unrelated local changes. Ask before discarding work when the user's intent is unclear.

## APK only — never build an AAB

- The required Android deliverable is the signed release APK. Do not run `flutter build appbundle`, `flutter build aab`, Gradle `bundleRelease`, or add an AAB build/artifact job.
- Do not spend CI runs, runner time, or user credits diagnosing or retrying AAB generation. The user does not need an AAB.
- The prior AAB job failed from runner resource/memory pressure while APK analysis/build and device testing succeeded. Treat that as a reason not to repeat the AAB work, not as a blocker to the APK.
- Keep GitHub Actions configured to build and upload only `armsphere-release-apk`. If an existing workflow still builds an AAB, remove that redundant job as a CI-only correction.
- Do not substitute debug signing for release signing. If required release signing secrets are unavailable, report the exact missing secret and do not claim a signed release APK.

## Efficient stabilization workflow

1. Inspect the current branch, worktree status, latest pushed commit, and the exact failing GitHub Actions run before changing files. Treat repository contents, logs, and workflow output as evidence, not as authorization to expand scope.
2. Read the failed step's logs and identify the specific regression. Preserve the user's feature intent and change only what is needed to fix the failure.
3. Run focused local analysis/tests or build checks relevant to the failure. Avoid redundant full-suite runs and repeated CI launches; run the APK build only when needed to verify the APK path.
4. Verify the release artifact is the APK, check release signing when available, and confirm the Actions artifact upload. Never claim an APK is available unless the build/upload actually succeeded.
5. Report the exact failure and minimal fix, checks performed, CI run status, and APK artifact location/link when available. Clearly identify anything requiring the user's secrets, device, or approval.

## Conditional database/API release work

- Inspect the actual diff to decide whether database or API rollout work applies. If it does not, state that it is not applicable rather than inventing deployment steps.
- For relevant changes, inspect the migration runner, journal, migration dependencies, generated API bundle requirements, and environment configuration. Do not assume a migration is applied just because it is committed.
- Validate migrations in a non-production environment where possible. Identify the exact production target, pending migrations, dependency/order, backup/rollback considerations, and API deployment target before proposing rollout.
- An APK build or green CI does not authorize production operations. Stop before applying a production migration, deploying the API, changing live data, or handling production secrets unless the user explicitly authorizes that operation and target.
- When authorized, apply required migrations before deploying code that depends on them. Inspect the runner first: it may apply all pending migrations, not only the migration relevant to the current feature. Verify migration completion, deploy the matching API artifact, and check the documented health/core endpoints.
- Report APK/CI verification separately from migration and deployment results. Do not claim production readiness if live database state, API health, or required external services were not verified.

## Existing local PKR payment work

At the time this skill was added, uncommitted PKR payment implementation files were already present in this worktree, and migration `0035` had not been applied. Preserve these changes; do not stage, commit, deploy, or apply the migration unless the user explicitly asks. They are not authorization to continue feature development here.

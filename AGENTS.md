# ArmSphere Agent Instructions

These instructions apply to every agent or AI assistant working in this repository. Read them before making changes.

## 1. Who owns which work

- The founder owns product decisions, feature development, architecture changes, and all UI/UX work. Those changes are made in Google AI Studio and pushed to GitHub.
- This workspace is primarily for the follow-up engineering work: inspect the pushed changes, diagnose CI/analyzer/test/build failures, make minimal fixes, and produce the Android release APK.
- Do not independently add features, redesign screens, change product behavior, or repeat work already done in Google AI Studio. A request to diagnose or fix CI is not permission to expand product scope.
- If a failure needs a product decision or a behavior change that is not obvious from the existing implementation, explain the evidence and ask the founder rather than guessing.
- Database migrations, API deployment, and production configuration are conditional release tasks: assess them when the pushed changes touch the database/API or the founder asks for a production release. They are not automatic consequences of building an APK. Never perform production-changing actions without the founder's explicit authorization.

## 2. Android deliverable: APK only

The required deliverable is the signed release APK. An Android App Bundle is not needed.

- Never run or add `flutter build appbundle`, `flutter build aab`, Gradle `bundleRelease`, or an AAB artifact job.
- Do not investigate, retry, optimize, or spend CI runs/credits on AAB generation. Earlier AAB attempts caused runner memory/resource problems and wasted time; APK success is the goal.
- GitHub Actions must build and upload only the `armsphere-release-apk` artifact. If a workflow still contains an AAB build, remove that redundant AAB path as a narrowly scoped CI correction.
- Build the APK with the production release signing configuration. Never fall back to debug signing or report a signed APK unless signing was verified.
- The workflow uses the GitHub secrets `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD`. If a required secret is absent, report the exact missing secret by name; never print, request, or expose its value in logs or chat.
- The expected APK path in the current workflow is `apps/mobile/build/app/outputs/flutter-apk/app-release.apk`; the uploaded artifact is named `armsphere-release-apk`. Inspect the current workflow before relying on paths or names, since repository configuration can change.

## 3. Do not run CI for every small change

The founder intentionally batches meaningful work before requesting Flutter analysis and a full CI/APK run. Each workflow run consumes time and runner resources.

- A small edit, intermediate commit, documentation-only change, or routine push is not by itself a reason to run Flutter analysis, the full test suite, or an APK build.
- Wait until the founder says the changes are ready for a CI/Flutter/APK verification run, or clearly asks to run CI now.
- If the founder asks only for a code fix, perform the smallest relevant local check that is available; do not start a full remote workflow unless requested or necessary to complete the stated task.
- Do not install a Flutter SDK locally just to duplicate the preferred GitHub verification path. If Flutter is already available and a focused local check will help, it may be used; otherwise report that verification will happen in GitHub Actions when the founder is ready.
- Before manually dispatching a workflow, inspect its current triggers. The current `.github/workflows/flutter-analyze.yml` has `workflow_dispatch` and push/PR filters for `main` and `master`; a push to another branch may not start it automatically. Never create duplicate runs just to discover this.
- If the founder has asked to run CI, use the existing appropriate workflow and the intended branch/commit. Do not trigger unrelated deployment or production workflows.

## 4. Standard workflow after a Google AI Studio push

### A. Establish the exact state

1. Check the current repository, branch, `git status`, latest commit, and remote before editing.
2. Keep the founder's pushed feature/UI changes intact. Treat the current GitHub commit and its actual diff as the subject under test.
3. If an Actions run or URL is supplied, inspect that exact run and its failed job/step first. Do not diagnose from a badge, summary, or guessed cause alone.
4. If there is no run and the founder has not asked to start CI, do not launch one merely because a push occurred.

Useful GitHub CLI commands (replace placeholders with values read from the current repository/run):

```powershell
gh run list --branch <branch> --limit 10
gh run view <run-id>
gh run view <run-id> --log-failed
gh run download <run-id> --name armsphere-release-apk
```

Use the repository's actual workflow file and run information; do not assume old run IDs, branch names, workflow names, or artifact availability.

### B. Diagnose and fix narrowly

1. Read the full relevant error context and identify the first actionable failure, not just later cascading errors.
2. Trace the failure to the smallest responsible file or configuration.
3. Make the smallest root-cause fix that preserves intended product behavior and the founder's UI/feature work.
4. Follow existing project patterns and dependency declarations. Do not invent packages, upgrade Flutter/Gradle/Android toolchains, or alter signing behavior as a shortcut.
5. Add or adjust focused tests only when appropriate for a behavior or regression introduced by the fix. Do not change unrelated tests to make a run appear green.
6. Preserve unrelated worktree changes. Never use destructive resets, overwrite files wholesale, stage broad globs, or include unrelated edits in a commit.

### C. Verify only what is needed

- For a Dart/Flutter failure, run the focused analyzer/test locally only if Flutter is installed and available; otherwise rely on the requested GitHub Flutter workflow.
- For API/Node failures, inspect the package scripts and run the narrowest relevant check first. Run broader checks only when the change or failure warrants them.
- For workflow/configuration edits, validate the workflow syntax and inspect the resulting diff.
- Once the founder requests a full verification batch, use GitHub Actions to run the repository's Flutter analysis and tests and the Android release APK build. Avoid duplicate runs if an existing run on the exact commit already gives the required evidence.
- The current Flutter workflow includes analyzer execution and mobile tests; inspect its live contents because the job set may evolve.

### D. Confirm and report the APK result

Do not say "APK ready" merely because analysis passed or a Gradle task started.

Confirm, from the exact run:

1. The analyzer and required tests passed.
2. The release APK build passed.
3. Release signing verification passed (not debug-signed).
4. The `armsphere-release-apk` artifact upload succeeded and the artifact is available for download.

Report the tested commit/run, any failures fixed, checks that actually passed, and the artifact link or download instructions. Clearly identify anything not verified. Do not claim every workflow is green unless each relevant workflow was checked.

### E. Check database/API release impact when relevant

Do this assessment when the pushed diff changes a database schema/migration, API behavior, API configuration, or when the founder asks for a production release. If none apply, say migrations/deployment are not applicable to this change; do not invent rollout work.

1. Inspect the actual diff for migration files, schema changes, API routes/services, generated API bundles, and environment/config changes. Identify which app/API release consumes them.
2. Read the migration runner and migration journal. Map dependencies and order. Determine which migrations must already be applied and which are pending; never infer production database state from files in Git.
3. Keep the migration journal and migration files in sync. Validate migrations against a non-production database or the repository's existing migration checks where available.
4. Before proposing a production rollout, identify the exact target environment/database, required secrets, migration(s), deployment target, and rollback/backup considerations. Never print or request secret values.
5. A new APK or green CI run does not authorize applying a migration, changing live data, or deploying an API. Do these only after the founder explicitly authorizes the production operation. If authorization or target environment is unclear, stop before the irreversible step and ask.
6. When authorized, follow the repository's existing release procedure. Apply required database migrations before deploying API code that depends on them; do not run the migration script blindly because it may apply every pending migration in the configured folder. Verify migration completion, deploy the matching API build, then check the documented health/core endpoints and relevant behavior.
7. Report separately what was validated in CI, what was deployed, which migration(s) were applied, which environment was targeted, and what remains unverified. If deployment is not authorized or cannot be verified, state that plainly and provide the required next action.

## 5. Commit and push discipline

- Commit or push only when the founder asks, or when their request clearly includes publishing the fix.
- Before committing, inspect staged paths and ensure only task-related changes are staged. Use a focused commit message and include the repository's required co-author trailer.
- Push only the intended branch. Verify the remote branch points to the commit after pushing.
- Do not amend existing commits or rewrite history unless explicitly requested.
- Never commit secrets, local signing files, generated credentials, or unrelated worktree changes.

## 6. Keep these operational lessons

- A successful release APK is the goal; the AAB is unnecessary for this workflow. Do not let an AAB failure block an otherwise successful APK.
- One prior GitHub Actions run (`48613770934`) passed Flutter analysis/tests and APK build/upload, and the founder confirmed the APK worked on a physical Android phone. This is historical evidence, not proof that a future commit passes.
- The Android release build requires production signing secrets. Missing credentials are a clear blocker; debug signing is not an acceptable substitute.
- Analysis, tests, APK build/signing, artifact upload, and real-device testing are distinct checkpoints. State which ones are verified rather than collapsing them into a single "green" claim.
- Keep fixes surgical, avoid repeated work, and be transparent about blockers and unverified steps.

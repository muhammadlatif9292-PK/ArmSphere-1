# ArmSphere Official Android APK Release Procedure

This document defines the manual, owner-controlled process for publishing an official signed ArmSphere Android APK and updating the Launch Hub Download Centre (`apps/admin-web/src/config/release.json`).

**Hard rules:**
- **APK only** — never build or publish an `.aab` / Android App Bundle.
- **Never** publish a debug, PR, local-development, or Motion Lab (`ARMSPHERE_MOTION_LAB=true`) APK.
- Draft releases and CI artifacts must **never** make the public website downloadable on their own.

---

## Owner Prerequisites (One-Time Setup)

1. **Verify production signing certificate & offline backup**
   - Confirm an encrypted offline backup of the production upload keystore and passwords exists outside GitHub.
   - Extract and record the production certificate's public **SHA-256 fingerprint** (64 hex chars, no secrets).
   - Store the public fingerprint as the GitHub repository **Variable** (not secret): `EXPECTED_SIGNING_CERT_SHA256`.
   - Confirm all 4 repository **Secrets** remain configured: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`.

2. **Configure protected GitHub Environment `production-release`**
   - In GitHub **Settings → Environments**, create `production-release`.
   - Add **Required reviewers** (owner account) and restrict deployment branches to `main`.
   - In `.github/workflows/release-android-apk.yml`, `environment: production-release` gates **both** `build-and-verify` (before any signing secret is accessed, keeping `contents: read`) and `draft-github-release` (`contents: write`).
   - Merely referencing `environment: production-release` in YAML does **not** enforce approval unless the reviewer rule is configured in GitHub Settings.

---

## Per-Release Procedure (8 Steps)

1. **Verify signing & backup status** — confirm no keystore rotation occurred (changing the keystore breaks in-place updates for existing Android installs with `INSTALL_FAILED_UPDATE_INCOMPATIBLE`).
2. **Confirm `production-release` environment protection** — verify the required reviewer rule is active on GitHub.
3. **Bump app version deliberately** — update `apps/mobile/pubspec.yaml` (`version: X.Y.Z+BUILD`) on `main` via a reviewed PR. `BUILD` (`versionCode`) must be **strictly greater** than every prior `v*` Git tag's `versionCode`.
4. **Run the dedicated release workflow** — manually dispatch `.github/workflows/release-android-apk.yml` from **`main`** with:
   - `version_tag`: exact `vX.Y.Z` matching `pubspec.yaml`
   - `release_notes`: concise plain-text notes (no HTML)
   - `confirm_public_release`: `true`
   - The workflow refuses non-`main` refs, existing tags/releases/drafts, missing signing inputs, debug keys, certificate fingerprint mismatches (`apksigner verify --verbose --print-certs`), or APK manifest mismatches (`aapt2 dump badging` verifying `com.armsphere.app`, `versionName`, `versionCode`, and real `minSdkVersion`), and creates a **DRAFT** GitHub Release only.
5. **Inspect the draft release** — confirm:
   - Attached assets are strictly `armsphere-vX.Y.Z.apk`, `armsphere-vX.Y.Z.apk.sha256`, and `release.json`.
   - Complete every mandatory check in **Pre-Publication Device Verification** below before publishing.
6. **Publish the GitHub Release** — only after inspection passes, click **Publish release** manually in GitHub UI.
7. **Update website static metadata** — copy the verified `release.json` asset contents into `apps/admin-web/src/config/release.json` on a fresh feature branch, then:
   - set `"publishedAtUtc"` to the actual published GitHub Release timestamp (`gh release view vX.Y.Z --json publishedAt --jq .publishedAt`), not the earlier draft `builtAtUtc` timestamp;
   - set `"available": true`.
8. **Review, merge & verify Vercel deploy** — open a PR with the `release.json` update, verify `tsc` / Vitest / `vite build` / CI pass, merge into `main`, and verify `https://arm-sphere-1.vercel.app/` and `/download` display the exact version, date, size, notes, SHA-256, and download URL.

## Pre-Publication Device Verification (Mandatory for D1.4)

> These checks are **mandatory before publishing any official release** and have **not yet been executed or passed** on an official `armsphere-vX.Y.Z.apk` draft release. Do not treat CI compilation alone as proof of install or upgrade safety.

1. **Package / application ID:** confirm the APK's package ID is exactly `com.armsphere.app` (for example via `aapt2 dump badging`, `apkanalyzer manifest application-id`, or Android app details).
2. **Version name & code:** confirm `versionName` matches `vX.Y.Z` and `versionCode` matches `apps/mobile/pubspec.yaml` and is strictly greater than every prior official release.
3. **APK signature & pinned certificate:** verify the signature via `apksigner verify --verbose --print-certs armsphere-vX.Y.Z.apk`, reject any debug certificate, and confirm the certificate SHA-256 digest matches `EXPECTED_SIGNING_CERT_SHA256`.
4. **SHA-256 file checksum:** download the draft APK and `.sha256` file and confirm `sha256sum -c armsphere-vX.Y.Z.apk.sha256` (Linux/macOS) or `Get-FileHash -Algorithm SHA256 .\armsphere-vX.Y.Z.apk` (Windows PowerShell) matches verbatim.
5. **Fresh installation:** install the draft APK cleanly on a physical Android test device and confirm normal startup.
6. **In-place upgrade installation:** install the draft APK **over an existing ArmSphere installation WITHOUT uninstalling the existing app first**.
7. **Matching signing identity:** confirm the draft APK has the same signing certificate identity as the installed ArmSphere app (no `INSTALL_FAILED_UPDATE_INCOMPATIBLE` mismatch).
8. **Login / session survival:** confirm an already signed-in user remains signed in (or handles token refresh cleanly) after upgrading.
9. **Local data & state preservation:** confirm existing local user data, Hive preferences, selected visual theme (`classicArena` or `forgedMythic`), and cached QR pass remain intact where expected.
10. **Post-update smoke test:**
    - Cold launch (startup splash/branding, zero crash).
    - Authentication / session state.
    - Live API connectivity.
    - Theme persistence across restart.
    - Official QR pass access.
    - Android system back navigation.
    - Relevant core application flows (Arena, Events, Discover, Passport, Community).

## Rollback

If a published release has a critical defect, revert `apps/admin-web/src/config/release.json` to `{ "available": false, "channel": "production" }` (or the previous verified release JSON) via PR so the website immediately hides the broken download link.

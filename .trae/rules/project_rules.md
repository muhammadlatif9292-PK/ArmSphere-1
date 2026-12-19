---
description: "Canonical ArmSphere orientation, Entire Brain shared memory, and safety rules"
alwaysApply: true
---

# ArmSphere — Trae Project Rules

Canonical brief and hard rules live in `AGENTS.md` and `docs/launch-hub-plan-v0.4.md`. Follow them as the single source of truth.

## Orientation Protocol
1. Read `AGENTS.md` and `docs/launch-hub-plan-v0.4.md` before planning or editing.
2. If the `entire` CLI is installed (`command -v entire` / `where.exe entire`), read `.entire/agent-guide.md` and run:
   - `entire brain brief "<task>" --json`
   - `entire brain recall "<topic>" --json`
   Record durable decisions/gotchas with `entire brain remember "<fact>" --path <category.sub.type> --json` (never secrets or tokens).
3. If `entire` is unavailable, orient from `git log -n 10 --oneline`, `AGENTS.md`, and `docs/launch-hub-plan-v0.4.md`.

## Safety Reminders
- No local Flutter/Dart SDK — GitHub Actions CI is the only Flutter verifier.
- Branch from `origin/main`; never push to `main`; no commits/pushes/PRs/deploys without explicit owner approval.
- This repository is **PUBLIC**: keep `push_sessions: false` in `.entire/settings.json` and never commit secrets or raw transcripts.

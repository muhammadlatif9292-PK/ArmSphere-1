# ArmSphere — GitHub Copilot Instructions

Canonical brief and hard rules live in `AGENTS.md` and `docs/launch-hub-plan-v0.4.md`. Do not duplicate or override them here.

## Orientation Protocol
1. Read `AGENTS.md` (architecture, CI-only Flutter rule, hard rules) and `docs/launch-hub-plan-v0.4.md` before editing.
2. If the `entire` CLI is on `PATH`, read `.entire/agent-guide.md` and start substantive tasks with:
   - `entire brain brief "<task>" --json`
   - `entire brain recall "<topic>" --json`
   Record new durable decisions/invariants with `entire brain remember "<fact>" --path <category.sub.type> --json` (never secrets or tokens).
3. If `entire` is unavailable (e.g., Copilot cloud agent), orient from `git log -n 10 --oneline`, `AGENTS.md`, and `docs/launch-hub-plan-v0.4.md`.

## Safety Reminders
- Branch from `origin/main`; never push to `main`; no commits/pushes/PRs/deploys without explicit owner approval.
- This repository is **PUBLIC**: keep `.entire/settings.json` with `push_sessions: false` and never commit raw transcripts or secrets.

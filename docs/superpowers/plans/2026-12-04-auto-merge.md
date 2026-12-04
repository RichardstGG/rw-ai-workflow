# Auto-merge Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Gate script that merges a PR only when every condition holds, plus the ai-run flow around it (dispatch approval, no automatic escalation, auto Cleanup, 待人工驗證 tracking issue).

**Architecture:** `scripts/auto-merge.sh` holds every mechanical check and the only `gh pr merge` call; `gh pr merge` stays denied to Claude. Skill text carries the judgment steps (Scope check, asking Richard).

**Tech Stack:** bash, gh, tests/run.sh with a per-test gh double.

**Spec:** `docs/superpowers/specs/2026-12-04-auto-merge-design.md`

## Global Constraints
- `RW_AUTO_MERGE=false` and `RW_HUMAN_REVIEW=('.github/*' 'AGENTS.md' 'CLAUDE.md')` defaults (lib.sh + templates/config.sh).
- Merge command: `gh pr merge <PR> --merge`.
- Exit codes: 0 merged | 2 a gate failed (nothing merged, one `- <reason>` line per failure) | 64 usage / no PR in task state.
- Labels `ai:human-review`, `ai:verify`; tracking issue title `待人工驗證`.

## Review Focus
- A failing condition must never be masked by an earlier passing one → each test sets exactly one failure and asserts no `gh pr merge` call.
- Glob `*` crosses `/` (`contracts/*` matches `contracts/a/b.yaml`) → test.
- Empty `--verify` file posts nothing → test.
- Verify comment goes to an existing `ai:verify` issue instead of creating a second → test.
- `RW_AUTO_MERGE=false` blocks even when everything else passes → test.

---

### Task 1: auto-merge.sh
**Files:** Create `scripts/auto-merge.sh`, `tests/auto-merge.test.sh`; Modify `scripts/lib.sh` (defaults), `templates/config.sh`.

Usage: `auto-merge.sh [--verify FILE]` inside the issue worktree; N from `rw_issue`, PR from task state, review from `$RW_LOGS/issue-N/review.md`.
Checks (collect all failures, then decide): RW_AUTO_MERGE; issue labels lack `ai:human-review` (`gh issue view N --json labels`); changed files (`git diff --name-only origin/<base>...HEAD`) vs RW_HUMAN_REVIEW; last VERDICT in review.md is APPROVE; `gh pr checks --json bucket` all pass/skipping; `gh pr view --json headRefOid,isDraft,mergeable` → head == HEAD, not draft, mergeable != CONFLICTING; `git status --porcelain` empty.
On success: merge; then if FILE has content, comment on the open `ai:verify` issue (create with `gh issue create --title 待人工驗證 --label ai:verify` when none).

- [ ] Write tests (one per condition + happy path + verify posting/creation + empty verify), run → FAIL.
- [ ] Implement; `bash tests/run.sh` → no `not ok`.

### Task 2: Skill, setup, docs, version
**Files:** `skills/ai-run/SKILL.md`, `skills/ai-setup/SKILL.md`, `README.md`, `.claude-plugin/plugin.json`.
- [ ] ai-run: dispatch approval list; agy→Codex and any escalation ask; Finalize 6 agy-findings fix round; Finalize 7 Scope check + auto-merge.sh + reports; main conversation auto Cleanup on `merged`; `ai:human-review` at planning; Apply review re-runs gate.
- [ ] ai-setup: labels + config keys. README: flow + config. Version 0.4.0 (plugin.json + README line 3).
- [ ] `bash tests/run.sh`; commit, push, PR.

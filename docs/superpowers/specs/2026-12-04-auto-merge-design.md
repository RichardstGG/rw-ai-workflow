# Auto-merge — design

## Intent
Richard sets goals, approves the approach (the plan written into the issue, plus Figma when he asks for it), and the rest runs unattended: implement, verify, review, **merge**, clean up. The workflow stops for him only when a PR needs a human review or goes beyond what he approved.

Why: today every PR waits for him to merge, even routine ones he already approved at planning time. Screens are reviewed in Figma before implementation (on request, for UI changes or complex architecture), so nothing visual has to be checked at PR time.

## Goals
- A PR that meets every gate condition is merged by the workflow, and Cleanup runs right after.
- A PR that fails any condition stops with the reasons, and Richard decides.
- Manual-verification items (real devices, field tests) do not block a merge. They are collected in one GitHub tracking issue for him to work through later.
- Architecture PRs (new or changed architecture docs, as opposed to development) always wait for Richard.

## Non-goals
- Screenshot or visual checks at PR time (Figma happens at planning).
- GitHub native auto-merge, branch protection, CODEOWNERS (PRs are opened from Richard's own account, so he cannot approve them, and agy's review is a comment, not a GitHub review).
- Changing how issues are planned or approved (`ai:ready` stays the approval).

## Anti-goals
- Claude able to merge without the gate: raw `gh pr merge` stays denied, and the gate lives in a script Claude cannot skip.
- An architecture or sensitive-path PR merged without Richard.
- Repos that did not opt in starting to auto-merge.

## Approaches
- **A (picked): gate script `auto-merge.sh`.** Deterministic checks in a script (the `hc-spawn.sh` pattern); only judgment that needs the issue text (Scope) stays with Claude, before the call.
- B: GitHub auto-merge + branch protection + CODEOWNERS. Dropped: self-approval is impossible and agy's verdict is not a GitHub review.
- C: Claude decides and runs `gh pr merge`. Dropped: needs the merge permission opened, and every gate becomes self-discipline.

## Decided
- **Opt-in per project**: `RW_AUTO_MERGE=false` by default in `config.sh`. Off → today's flow unchanged (PR left for Richard).
- **Gate** (`auto-merge.sh`, run in the issue worktree after Finalize 6). Merges only when all hold:
  1. `RW_AUTO_MERGE=true`.
  2. The issue does not carry `ai:human-review`.
  3. No changed file (`git diff --name-only <base>...HEAD`) matches a glob in `RW_HUMAN_REVIEW` (config array).
  4. The latest agy verdict (`$log/review.md`, last `VERDICT:` line) is APPROVE.
  5. Every PR check is pass or skipped (none failing or pending); no checks at all is fine.
  6. The PR head equals the worktree HEAD and the worktree is clean (what was reviewed is what gets merged).
  7. GitHub reports the PR mergeable (no conflict) and not draft.
  Merge: `gh pr merge --merge` (merge commit, as the repos use today; `cleanup.sh` needs the branch to be an ancestor of base).
  Any failure: nothing merged, each failed condition printed, exit 2.
- **Scope check** stays with the issue Claude (the Scope is prose in the issue): changed files outside Scope → do not call the script; stop and ask.
- **Architecture PRs** are caught twice: the main Claude labels the issue `ai:human-review` at planning when the issue changes architecture docs or is otherwise for Richard's eyes; `RW_HUMAN_REVIEW` paths catch what planning missed. Template default: `.github/*`, `AGENTS.md`, `CLAUDE.md`. Each project adds its own (RoadScope: `docs/decisions/*`, `docs/master-plan.md`, `docs/engineering-rules.md`, `contracts/*`, dependency manifests and lockfiles, signing/release config, `supabase/migrations/*`).
- **agy not approving**: the issue Claude turns agy's findings into a fix brief and redispatches once (same implementer, Apply review steps 2–4 with agy as the source); still not APPROVE → stop and ask.
- **Manual-verification items** (QUESTIONS / 待人工驗證 from the worker report): after a successful merge, `auto-merge.sh --verify FILE` posts them as one comment (`#N <PR>` + items) on the open issue labelled `ai:verify` (title `待人工驗證`), creating it if missing. Empty file → nothing posted.
- **After merge**: issue Claude reports `hc-tell.sh parent "#N merged <PR>；待驗證：<n 項 | 無>"`; the main Claude runs `cleanup.sh N` on that report without asking, and tells Richard one line.
- **Stop → ask**: the PR stays as it is (draft or ready), the issue gets `ai:review`, and the report to the main Claude starts with `需要你審：` plus the reasons. The main Claude relays it.
- **After Apply review** (Richard's comments on a stopped PR): the gate runs again; `ai:human-review` and `RW_HUMAN_REVIEW` paths still block, so those PRs are always merged by Richard.
- Labels: setup creates `ai:human-review` and `ai:verify` with the others.
- Permissions: `auto-merge.sh` is covered by the existing `*/rw-ai-workflow/*/scripts/*.sh` allow; `gh pr merge` stays in deny.

## Dispatch approval (added 2026-12-04)
- Before 派工, unless Richard already named the worker/model for an issue, the main Claude lists for each issue: issue Claude model (Sonnet/Opus), worker, worker model, one-line reason; it dispatches only after Richard approves. His approval covers exactly what was listed.
- Escalation is never automatic: when a stronger worker or model looks necessary (e.g. Codex terra/sol cannot fix it → Opus; agy failed twice → Codex), the issue Claude stops, reports to the main Claude with the failure reasons and the proposed worker/model, and waits for Richard's OK. The agy→Codex automatic switch becomes this ask.
- Retrying once with the same worker and model (Finalize 2 redispatch, agy-findings fix round) stays automatic: it is not an escalation.
- Out-of-quota handling is unchanged (it already asks).

## Rollout (confirmed by Richard 2026-12-04)
- RoadScope `config.sh` after this merges: `RW_AUTO_MERGE=true` and `RW_HUMAN_REVIEW=('.github/*' 'AGENTS.md' 'CLAUDE.md' 'docs/decisions/*' 'docs/master-plan.md' 'docs/engineering-rules.md' 'contracts/*' 'supabase/migrations/*' '*pubspec.yaml' '*pubspec.lock' '*.gradle' '*.gradle.kts' '*gradle.properties' '*package.json' '*package-lock.json' '*Podfile' '*Podfile.lock' '*.entitlements' '*key.properties' '*.xcconfig')`.
- agy→Codex asks too (see Dispatch approval).

## Constraints
- Old caches stay usable; a running issue Claude on an older version keeps its manual flow.
- Bash, `gh`, existing test doubles; no new dependencies.

## Left to the builder
- Exact output wording of the script; how tests fake `gh` (a per-test double, like `ci-wait.test.sh`).
- Glob matching: bash `[[ $f == $pat ]]` (`*` crosses `/`), documented in the template.

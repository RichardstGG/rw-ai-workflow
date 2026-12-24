# rw-ai-workflow

**Version:** 0.6.0

A Claude Code plugin for a three-agent workflow on GitHub issues, with every agent running through Orca:

- **Claude** plans issues, verifies on the host, commits, pushes and opens draft PRs.
- **Antigravity** implements ordinary issues and **Codex** the ones that need it, each in its own git worktree; the dispatching Claude picks the worker and model per issue, and asks you before moving an issue to Codex after agy fails twice in a row.
- **Antigravity (agy)** reviews every PR and posts a comment (APPROVE → ready for review, otherwise draft); it can also implement on request.
- With auto-merge on, a PR that passes every gate is merged and cleaned up without you; the rest stop and wait for you. **Claude Sonnet** is the other fallback implementer, and **Claude Opus** (effort high) runs only when you name it.

Nothing is added to the project's git history. Everything the workflow keeps lives outside the repo:

```
~/projects/<Repo>/                   # main checkout (any path works)
~/worktree/<owner>__<repo>/issue-N/  # one worktree per issue, branch ai/issue-N
~/automation/
├── projects/<owner>__<repo>/        # config.sh, optional verify.sh
├── task-state/<owner>__<repo>/      # issue-N.env: worker, Orca ids, worktree, PR; issue-N.reviewed, issue-N.verified
└── logs/<owner>__<repo>/issue-N/    # task files, review.diff, review.md, verify.log
```

Override the roots with `RW_HOME` (default `~/automation`) and `RW_WORKTREES` (default `~/worktree`).
Inside the repo it only touches files git does not track: `.git/info/exclude` and `.claude/settings.local.json`.

## Requirements

`git`, `gh` (logged in), `python3`, Orca (running, with its `orca` CLI on PATH), `claude`, `codex` (logged in).
Optional: `agy` (reviews, agy work).

## Install

```
/plugin marketplace add RichardstGG/rw-ai-workflow
/plugin install rw-ai-workflow@rw-ai-workflow
```

Then, inside a repo: ask Claude to run **ai-setup**. It checks the tools, writes `~/automation/projects/<owner>__<repo>/config.sh`,
adds the project to Orca, finds or drafts a verify script, and (with your OK) creates the `ai:*` labels.
Rerun ai-setup after a plugin update, so new permission rules apply.
Default models: agy's in `config.sh` (`AGY_WORK_MODEL`, and `AGY_MODEL` for reviews), Codex's model and effort in `~/.codex/config.toml`.

## Start and watch

In Orca, open the project's main workspace and start a Claude there: that is the main conversation.
You only need to talk there: progress, questions and results of every issue come back to it. Everything else is for looking.

Where to look in Orca's sidebar (`<r>` is the repo name in lower case):

| Workspace | What is in it |
|---|---|
| the project's main workspace | the main conversation, and one chat or terminal tab per issue: `<r> #N issue Claude` |
| `issue-N` (one per issue, linked to the GitHub issue) | terminal tabs `<r> #N worker (agy)` (or `codex`, `claude`, …), `<r> #N verify` and `<r> #N reviewer (agy)` |

Click a chat or tab to follow it, also after it has finished; they stay until Cleanup. Only restarting a role (a second attempt, another review or verify) replaces its tab.
The one case where you have to click into a tab is a prompt only you can answer, such as trusting a folder or signing in; the main conversation then names the workspace and the tab.
Orca opens issue Claudes as chats or as terminal tabs, following its own Chat | CLI setting for new Claude tabs; the workflow is the same either way, and a chat is easier to read. For chats, choose Chat for Claude in Orca's settings.
If you restart the main conversation, the new one takes over the earlier issues when it first messages one; do that before it dispatches new issues, because a conversation gets the reports of only one batch (Orca Run) at a time. Do not use a conversation that is itself an Orca worker as the main one: the reports of its issues can also go to the conversation that started it.
If the `issue-N` workspaces are missing from the sidebar, run ai-setup again: Orca hides worktrees it did not create until setup turns them on for the project.

claude asks once per new folder whether to trust it; trusting `~/worktree` once covers every worktree.
agy's trust does not cover subfolders, so `agy-launch.sh` adds each issue worktree to `trustedWorkspaces` in `~/.gemini/antigravity-cli/settings.json` (only paths under `~/worktree/<owner>__<repo>/issue-*`), and `cleanup.sh` removes the entry.

## Use

| You say | What happens |
|---|---|
| `開跑 #N` | agy or Codex (routed by complexity) implements issue N in `~/worktree/<owner>__<repo>/issue-N`, Claude runs verify on the host, pushes `ai/issue-N`, opens a draft PR, agy reviews |
| `開跑 #N agy` / `開跑 #N codex` / `開跑 #N claude` (Sonnet) / `開跑 #N opus` or `claude work` (Opus) | Same, with that implementer (optionally `開跑 #N agy gemini-4-neon-xhigh` to pick the model) |
| `派工 #N #M` | From the main conversation: one issue Claude per issue (Sonnet; Opus only after Claude asks you), each reporting back with one line |
| `PR #X 有 comment` | Claude turns your review comments into a fix brief for the same implementer |

If the implementer (agy or Codex) hits its usage limit, Claude stops and asks: the other implementer, Claude Sonnet, Claude Opus, or wait.
You approve the plan: before a dispatch, Claude lists each issue's worker and model unless you named them, and waits for your OK. Moving an issue to a stronger worker or model (agy → Codex, Codex → Opus, …) also waits for you.

### Auto-merge

Off by default. With `RW_AUTO_MERGE=true` in `config.sh`, the issue Claude runs `auto-merge.sh` after the review, and it merges only when every gate holds:
CI or host verify passed, agy approved, the PR head is the reviewed commit, no conflict, the issue is not labelled `ai:human-review`, and no changed file (for a rename, the old or the new name) matches `RW_HUMAN_REVIEW`.
With `RW_VERIFY=host`, `verify.sh` must have passed on exactly the content being merged, and any PR checks must be green too; with `RW_VERIFY=ci`, at least one PR check must have succeeded, so a PR without checks waits for you.
The reviewed commit and the verified content are recorded in task state by 0.5.1 and later: a PR reviewed or verified before that upgrade is not merged until the review and the host verify have run again.
Claude also checks the change stays inside the issue's Scope. Anything else stops with the reasons and waits for you; architecture PRs (label `ai:human-review` at planning, or a `RW_HUMAN_REVIEW` path) are always yours to merge.
Claude Code's auto mode ignores allow rules that start with a wildcard, so its classifier judges each `auto-merge.sh` call and sometimes blocks it. `setup.sh --allow-auto-merge` (ai-setup asks you first) allows that one script by its full path; a blocked call is reported as such, not as a failed gate.
Manual-verification items of merged PRs collect as comments on one open issue labelled `ai:verify` (「待人工驗證」).

### What limits the agents

**An issue Claude runs without permission prompts.** Orca starts it with `--dangerously-skip-permissions`, so what stops it is the deny list that setup writes to `.claude/settings.local.json`: merging with `gh pr merge` or `gh api` (only `auto-merge.sh` merges, after its checks), pushes to the base branch (`RW_BASE`; also a push that names no branch, or uses `HEAD`, `--all` or `--mirror`), force pushes, starting a worker directly, and opening or typing into terminals with `orca`.
A deny rule matches the text of a command and is not a sandbox: a form it does not list runs without a question, such as a push through a script, a shell variable, or a remote not named `origin` after `git -C`. For a hard stop, add a GitHub ruleset for your base branch that requires pull requests and blocks force pushes, without a bypass for the account the agents use.
Rerun ai-setup after changing `RW_BASE`, so the rules cover the new branch.
Workers and reviewers keep the limits they had: Codex its workspace-write sandbox, agy `--sandbox` with a per-session permission list, Claude workers auto mode without `git`, `gh` and `orca`.
Claude starts agents only through `orca-spawn.sh`, which accepts only the workflow's own programs.

### Before a worker starts

`orca-spawn.sh` runs `preflight.sh` first: `codex`/`agy` on PATH, the Codex model available to your account, agy set up and signed in. All problems are listed at once and no terminal is started.
Codex workers start without the update check and without your hooks (`RW_CODEX_HOOKS=true` loads them); `~/.codex/config.toml` is not changed.
agy's web search is refused without a prompt; `RW_AGY_SEARCH=true` approves it (`search_web` only).
If a worker still stops at a startup prompt, answer it in its tab; it then starts on its task by itself.

## Per-project verify

`scripts/verify.sh` runs, from the repo root, `~/automation/projects/<owner>__<repo>/verify.sh` or else the repo's own `scripts/ai/verify.sh`.
It should mirror the Linux-runnable part of CI and accept `--sandbox`, where steps needing sockets, D-Bus or the network print `ENV_LIMITED: skipped <step>` instead of running.

After the worker finishes, Claude checks its change on the host according to `RW_VERIFY` in `config.sh`:

- `host` (default): the full verify script runs on the host before the PR is opened.
- `ci`: the host only runs `quick-check.sh` (`git diff --check`, `bash -n` on changed `.sh`), then Claude pushes, opens the draft PR and waits for its CI with `ci-wait.sh`. Every check must end as pass or skipping: a failed CI run sends the failed job logs back to the worker, and a cancelled check stops and asks you about a rerun. A PR that triggers no check within 3 minutes (workflow `paths` filters) goes on to the review, but auto-merge leaves it to you. Use it once CI covers what verify does, to keep heavy builds off a busy host.

Example `config.sh` for a Flutter project whose tests need a local socket:

```bash
RW_BASE=main
RW_CODEX_NETWORK=true
RW_WRITABLE_ROOTS=("$HOME/.pub-cache" "$HOME/.dart-tool" "$HOME/.config/flutter" "$HOME/sdk/flutter")
RW_READ_ROOTS=("$HOME/.pub-cache" "$HOME/sdk/flutter")
```

## Upgrade from 0.5.x

0.6.0 replaces herdr core (`hc`) with Orca. The steps are the same from 0.5.0 and 0.5.1.

1. **Finish the issues that still run under hc first**, on 0.5.x: let them merge and run Cleanup. `hc ls --label rw_repo=<owner>__<repo>` lists what is left. 0.6.0 cannot see, message or stop hc terminals, and its Cleanup would remove the worktree under a running agent.
   To move an unfinished issue instead, commit what is worth keeping on `ai/issue-N` in its worktree and end its terminals (`hc kill <name>`, then `hc rm <name>`). After the update:
   - PR already open: say `PR #X 有 comment`; the worktree, task state and PR are reused.
   - No PR yet: run `git worktree remove ~/worktree/<owner>__<repo>/issue-N` in the main checkout and say `開跑 #N`; the branch is reused.
2. Note any change you made to a `command` line in `~/.config/herdr-core/templates/rw-*.md`. agy models go to `AGY_WORK_MODEL` and `AGY_MODEL` in `config.sh`; other edits do not carry over.
3. Update the plugin, restart Claude, and run **ai-setup** in each project. `config.sh` and `verify.sh` keep working unchanged. From 0.5.0, a PR reviewed before the update is reviewed and verified again before auto-merge.
4. Once no project needs 0.5.x, remove its templates from `~/.config/herdr-core/templates/`: `rw-codex.md`, `rw-claude.md`, `rw-claude-opus.md`, `rw-agy-work.md`, `rw-agy-review.md`, `rw-agy-review-lite.md` and their `.bak.rw-ai-workflow` copies. Move them to a backup folder rather than deleting them, and leave everything else there alone.
   The old `Bash(hc …)` rules in each project's `.claude/settings.local.json` do no harm; setup leaves them, and you can delete them by hand.

To go back, install 0.5.1 and run its ai-setup, which puts the templates back.

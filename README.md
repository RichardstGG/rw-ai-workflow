# rw-herdr-workflow

**Version:** 0.7.0

This is the **herdr core (`hc`)** version of the workflow formerly called rw-ai-workflow. The Orca version is [rw-orca-workflow](https://github.com/RichardstGG/rw-orca-workflow); [enable only one per project](#only-one-per-project).

A Claude Code plugin for a three-agent workflow on GitHub issues, with every agent running as a herdr core (`hc`) terminal:

- **Claude** plans issues, verifies on the host, commits, pushes and opens draft PRs.
- **Antigravity** implements ordinary issues and **Codex** the ones that need it, each in its own git worktree; the dispatching Claude picks the worker and model per issue, and an issue moves to Codex after agy fails twice in a row.
- **Antigravity (agy)** reviews every PR and posts a comment (APPROVE → ready for review, otherwise draft); it can also implement on request.
- With auto-merge on, a PR that passes every gate is merged and cleaned up without you; the rest stop and wait for you. **Claude Sonnet** is the other fallback implementer, and **Claude Opus** (effort high) runs only when you name it.

Nothing is added to the project's git history. Everything the workflow keeps lives outside the repo:

```
~/projects/<Repo>/                   # main checkout (any path works)
~/worktree/<owner>__<repo>/issue-N/  # one worktree per issue, branch ai/issue-N
~/automation/
├── projects/<owner>__<repo>/        # config.sh, optional verify.sh
├── task-state/<owner>__<repo>/      # issue-N.env: worker, hc terminal names, worktree, PR; issue-N.reviewed, issue-N.verified
└── logs/<owner>__<repo>/issue-N/    # task files, review.diff, review.md
~/.config/herdr-core/templates/rw-*.md   # hc templates installed by setup
```

Override the roots with `RW_HOME` (default `~/automation`) and `RW_WORKTREES` (default `~/worktree`).
Inside the repo it only touches files git does not track: `.git/info/exclude` and `.claude/settings.local.json`.

## Requirements

`git`, `gh` (logged in), `python3`, `hc` (herdr core, server running), `codex` (logged in).
Optional: `agy` (reviews, agy work).

## Install

```
/plugin marketplace add RichardstGG/rw-herdr-workflow
/plugin install rw-herdr-workflow@rw-herdr-workflow
```

Then, inside a repo: ask Claude to run **ai-setup**. It checks the tools, writes `~/automation/projects/<owner>__<repo>/config.sh`,
installs the `rw-*` hc templates, finds or drafts a verify script, and (with your OK) creates the `ai:*` labels.
Rerun ai-setup after a plugin update: the templates hold the plugin's scripts path.
Model and effort live in each template's `command` line; edit `~/.config/herdr-core/templates/rw-*.md` to change them.

## Start and watch

```
hc run --bg --name main --cwd ~/projects/<Repo> claude
hc attach main            # ctrl+\ detaches
```

`main` starts one issue Claude per dispatched issue (`<r>-N`), which starts its worker (`<r>-N-work`), verify (`<r>-N-verify`) and reviewer (`<r>-N-review`).
`<r>` is the repo name in lower case. Every terminal carries the labels `rw_repo`, `rw_issue`, `rw_role` and `rw_agent`:

```
hc ls --label rw_issue=101          # one issue's terminals
hc attach <r>-101-work              # watch or take over the worker
```

A terminal that waits for a person (a trust-this-folder prompt, a permission request) shows as `blocked`; Claude tells you which one to attach to.
claude asks once per new folder whether to trust it; trusting `~/worktree` once covers every worktree.
agy's trust does not cover subfolders, so `agy-launch.sh` adds each issue worktree to `trustedWorkspaces` in `~/.gemini/antigravity-cli/settings.json` (only paths under `~/worktree/<owner>__<repo>/issue-*`), and `cleanup.sh` removes the entry.

## Use

| You say | What happens |
|---|---|
| `開跑 #N` | agy or Codex (routed by complexity) implements issue N in `~/worktree/<owner>__<repo>/issue-N`, Claude runs verify on the host, pushes `ai/issue-N`, opens a draft PR, agy reviews |
| `開跑 #N agy` / `開跑 #N codex` / `開跑 #N claude` (Sonnet) / `開跑 #N opus` or `claude work` (Opus) | Same, with that implementer (optionally `開跑 #N agy gemini-4-neon-xhigh` to pick the model) |
| `派工 #N #M` | From the main conversation: one issue Claude terminal per issue (Sonnet; Opus only after Claude asks you), each reporting back with one line |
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

The plugin's permissions deny `gh pr merge` (only `auto-merge.sh` merges, after its checks), force pushes, `hc server *` and `hc send --force`.
Claude starts terminals only through `hc-spawn.sh` (which accepts only the workflow's own programs) and talks to them only through `hc-tell.sh`; raw `hc run` and `hc send` are not allowed, since they could run any command.

### Before a worker starts

`hc-spawn.sh` runs `preflight.sh` first, in the hc server's environment: `codex`/`agy` on PATH, the Codex model available to your account, agy set up and signed in. All problems are listed at once and no terminal is started.
Codex workers start without the update check and without your hooks (`RW_CODEX_HOOKS=true` loads them); `~/.codex/config.toml` is not changed.
agy's web search is refused without a prompt; `RW_AGY_SEARCH=true` approves it (`search_web` only).
If a prompt still swallows the task, answer it and Claude resends the task to the same worker with `hc-resend.sh`.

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

## Only one per project

rw-herdr-workflow and rw-orca-workflow answer to the same phrases and share `~/automation` and `~/worktree`. With both enabled, `開跑 #N` can go to either. Both can be installed; enable one per project:

```
claude plugin disable rw-orca-workflow@rw-orca-workflow --scope local    # in the project's main checkout, then restart Claude
```

Finish and clean up an issue with the plugin that started it. If the other one is asked to start an agent for it or to clean it up, it refuses, because it cannot see the agents that may still be running.
`config.sh`, `verify.sh` and logs work with both. The permission to run `auto-merge.sh` belongs to the plugin whose ai-setup ran last.

## Switch from another version

0.7.0 is 0.5.1 under a new name, plus the refusal above. The number is above 0.6.0 (the Orca version published as rw-ai-workflow) so that no release under the new name looks older than one under the old name.
The plugin has a new name, so `claude plugin update` does not get you here: an installed rw-ai-workflow stops loading after its marketplace is refreshed from this repo. `~/automation` and `~/worktree` stay as they are.

1. Let the running issues finish and run Cleanup with the old plugin. An issue Claude that is still running uses the old plugin's files.
   To move an unfinished issue from an Orca version (0.6.0 or rw-orca-workflow), commit what is worth keeping on `ai/issue-N`, close its chat and tabs in Orca, and clear them: `<scripts>/task-state.sh N DISPATCH= TERM_WORK= TERM_VERIFY= TERM_REVIEW=`. With a PR, then say `PR #X 有 comment`. Without one, run `git worktree remove ~/worktree/<owner>__<repo>/issue-N` in the main checkout and say `開跑 #N`; the branch is reused.
2. Install this plugin and remove the old one (for rw-orca-workflow, use its name in the last two lines, or [disable it per project](#only-one-per-project)):
   ```
   claude plugin marketplace add RichardstGG/rw-herdr-workflow
   claude plugin install rw-herdr-workflow@rw-herdr-workflow
   claude plugin uninstall rw-ai-workflow@rw-ai-workflow
   claude plugin marketplace remove rw-ai-workflow
   ```
3. Restart Claude, and with `hc server` running, run **ai-setup** in each project. It adds the new permission rules, moves an existing `auto-merge.sh` permission to this plugin, and keeps every other rule, so nothing that was denied becomes allowed.
   It also replaces the `rw-*` hc templates, which hold the plugin's path. A model you had set in one is in its `.bak.rw-herdr-workflow` copy; set it again.

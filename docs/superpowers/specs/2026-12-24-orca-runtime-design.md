# From herdr core (hc) to Orca — design

Date: 2026-12-24. Replaces the runtime in `2026-11-24-herdr-runtime-design.md`; the roles, the approval rules and the auto-merge gates in the other designs stay as they are. Checked against Orca 1.4.321, Claude Code 2.1.358 and agy 1.6.2.

## Intent
The owner keeps the workflow (plan, approve, dispatch, implement in a worktree, verify, draft PR, agy review, optional auto-merge, cleanup) and the phrases that drive it. Orca runs every agent; nothing needs hc.

## Non-goals
- hc as a second backend.
- Changing the auto-merge gates, or who approves a worker or model.
- Letting Orca create the worktrees (Decided 4).

## What hc did, and what does it now

| hc | Orca |
|---|---|
| Issue Claude: `hc run --outlive-parent claude --model …` | `orca orchestration worker-start --agent claude --model sonnet` (or `opus --effort high`) in the main checkout, through `orca-spawn.sh N issue` |
| Worker, reviewer: `hc run <template>` | `orca terminal create` in the issue's worktree, running `agy-launch.sh`, `codex-launch.sh` or `claude-launch.sh`, through `orca-spawn.sh` |
| Verify, CI wait: `hc run --no-notify` | The same kind of tab, running `verify.sh` or `ci-wait.sh`; exit code in `verify.exit`, output in `verify.log` and still on screen |
| Agent, model, effort: the template's `command` line | Fixed program names in `orca-spawn.sh`; `WORK_MODEL` per issue; defaults in `config.sh` (agy) and `~/.codex/config.toml` (Codex) |
| Labels `rw_repo`, `rw_issue`, `rw_role`, `rw_agent`; unique names | One Orca workspace per issue, linked to the GitHub issue; names that say issue and role, such as `<r> #N worker (agy)`; ids in task state (`DISPATCH`, `TERM_*`). `orca-spawn.sh` refuses a second agent unless Orca confirms the earlier one is gone (tabs by handle and by name) |
| Sending the task: typed in once the agent is ready | Issue Claude: Orca's task delivery. Worker, reviewer: the first prompt on the command line, with the worker's task in `.tmp/rw/task.md` |
| `hc-resend.sh` for a lost task | Not needed: a startup question no longer swallows the task |
| `hc-tell.sh parent` | `ask` for a decision, `worker_done` for the result; Orca wakes the main Claude |
| `hc-tell.sh N` | `reply` to a question, otherwise `send --to dispatch:<id>`; Orca reopens a finished issue Claude with its conversation |
| `hc wait` | `orca terminal wait --for tui-idle`; `blockedReason` names a trust or permission prompt |
| `hc read` | `orca terminal read` (`--screen` for what is shown now) |
| Notice that a child stopped | Orca's `escalation` message when an issue Claude stops without reporting |
| Folder trust | Unchanged: agy per worktree by `agy-launch.sh`, Codex by the main checkout, Claude by trusting `~/worktree` once |
| `hc kill`, `hc rm` | `cleanup.sh` closes the issue Claude's chat (stopping one that has not reported) and every terminal in the worktree, between its two safety checks |
| `hc attach` | Open the workspace in Orca |

Deleted: `hc-spawn.sh`, `hc-tell.sh`, `hc-resend.sh` and `templates/hc/` (the worker rules, once copied into four templates, are now `templates/worker-rules.md`). Added: `orca-spawn.sh`, `claude-launch.sh`.

## Decided
1. **The issue Claude is a native Orca worker (the owner's choice, 2026-12-24).** The alternative, `claude` in an Orca terminal, kept auto mode, but was not a chat, and Orca lets only a conversation that is not itself a worker hand a task to such a terminal.
   - What changes: Orca starts it with `--dangerously-skip-permissions`. Under hc, an action that no rule allowed was asked about or judged by auto mode's classifier. Now it runs unless a deny rule matches.
   - So the deny rules are its main limit. Tried in such a chat, the 0.5.1 rules stopped the plain forms of merging and force-pushing and of starting Codex, but not a force push through `git -C`, a merge inside `bash -c`, `--force-with-lease`, or a merge through `gh api`. The template now denies those too, and a second try refused all of them, in a chat and in a terminal.
   - An ordinary push to the base branch used to be asked about; without prompts it would skip CI, the review and `RW_HUMAN_REVIEW`. `setup.sh` now fills deny rules with `RW_BASE`, and they also stop a push that names no branch. Claude Code matches each part of a compound command separately, with quotes and redirections removed, so the rules start with `git push` or `git -* push` and leave `gh pr create --base <base>` and most commit messages alone. `git -C <dir> commit -m "… push"` would still match, so the skill commits with `-F`.
   - What is left: a deny rule matches command text and is not a sandbox. A form that no rule lists, such as a command written to a file and run from there, still runs. The merge rules can also refuse a harmless command that only mentions a denied one.
   - This applies to the issue Claude only.
   - Chat or terminal: `worker-start` has no flag for it. Orca follows the user's Chat | CLI setting for new agent tabs (receipt: `user_default`), except that workers started under a bot's chat are always chats (`chat_lineage`). Both take the same `orchestration` commands. As a terminal, Orca titles it `worker-task_<id>`, so `orca-spawn.sh` renames it, and the main Claude renames it again when a follow-up reopens it.
2. **Workers and reviewers run in terminals, not as Orca workers.** `worker-start` has no way to pass Codex's sandbox flags, agy's `--sandbox --settings` or Claude's `--disallowedTools`, and it started Claude with permission prompts skipped. They must not use `orca` either, which could open a terminal outside their sandbox, so they cannot report with `worker_done`; they write `report.md` or `review.md` as before.
   - agy and Claude workers are denied `orca`. Codex has no such rule: its instructions forbid it, and its sandbox blocks the network unless the project sets `RW_CODEX_NETWORK=true`; with that, only the instructions remain. `hc` had the same gap.
3. **`orca-spawn.sh` accepts only the workflow's program names**, as `hc-spawn.sh` did. The deny rules also cover raw `orca terminal create`, `split` and `send`.
4. **`new-worktree.sh` still makes the worktrees, under `~/worktree`.** agy's trust, Claude's one-time trust and issues already in progress depend on that path, and the script also sets up submodules and Codex's sandbox file. Orca hides worktrees it did not create, so `setup.sh` registers the project and sets its external worktree visibility to `show`; `new-worktree.sh` names the workspace `issue-N` and links the issue.
5. **`orca` calls in scripts use `--environment local`**, because the worktrees and logs are on this machine, and honour `ORCA_CLI_COMMAND`.
6. **The records auto-merge needs are written where they were.** `agy-launch.sh` writes `issue-N.reviewed` when it takes the diff, and `verify.sh` writes `issue-N.verified` only on a pass. Both run unchanged inside the new tabs.
7. **Everything stays open until Cleanup.** The owner talks only to the main conversation but wants to click into any agent, also after it finished. So the issue Claude is started with `--keep-open` (Orca would close it about two minutes after its report), and the tabs too. The verify tab ends in a shell instead of exiting, because Orca returned no output for a terminal whose program had exited; its exit code therefore goes to a file.
8. **Everything comes back to the main conversation**: progress as task notes, which do not interrupt it, decisions with `ask`, results with `worker_done`. For a prompt only a person can answer, the message names the workspace and the tab.

## What the owner loses or sees differently
- The issue Claude no longer asks for permission (Decided 1).
- No custom `rw-<name>` templates: another agent needs a line in `orca-spawn.sh`. Edits to the old templates' `command` lines do not carry over.
- A new main conversation has to take over the Run (`run-use`) before it can message issue Claudes that an earlier one started. The skill covers this. One conversation is bound to one Run at a time, so taking over an earlier Run stops the reports of its own.
- A main conversation that is itself an Orca worker shares its coordinator's Run, so reports of its issue Claudes can also go to that coordinator. The owner's own conversation gets its own Run.

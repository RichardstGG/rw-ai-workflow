#!/usr/bin/env bash
# usage: claude-launch.sh sonnet|opus   (started by orca-spawn.sh as rw-claude / rw-claude-opus, in an Orca terminal in the issue's worktree)
# Execs Claude as the worker, in auto mode and without git, gh or orca. opus runs with effort high.
# exit: execs claude | 1 no task file | 3 claude not installed | 64 usage
set -euo pipefail
case "$*" in sonnet) args=(--model sonnet) ;; opus) args=(--model opus --effort high) ;; *) echo "usage: claude-launch.sh sonnet|opus" >&2; exit 64 ;; esac
command -v claude >/dev/null || { echo "claude not found" >&2; exit 3; }
. "$(dirname "$0")/lib.sh"; rw_load
prompt=$(rw_work_prompt)
# the prompt comes first: --disallowedTools takes every word after it
exec claude "$prompt" "${args[@]}" --permission-mode auto --disallowedTools "Bash(git:*)" "Bash(gh:*)" "Bash(orca:*)"

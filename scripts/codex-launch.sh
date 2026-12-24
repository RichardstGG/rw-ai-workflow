#!/usr/bin/env bash
# usage: codex-launch.sh   (started by orca-spawn.sh as program rw-codex, in an Orca terminal in the issue's worktree)
# Execs Codex as the worker. Model: the issue's WORK_MODEL in task state (ai-run sets it), else ~/.codex/config.toml.
# Takes no arguments, so the allowed scripts/*.sh rule never lets Claude pass flags to codex (effort etc. go in
# ~/.codex/config.toml); Claude's settings also deny running it directly.
# Per launch only, so ~/.codex/config.toml stays as it is: no update check, and no hooks unless RW_CODEX_HOOKS=true
# (both can stop at a menu before the task starts).
# The task goes in as the first prompt, so a startup question cannot swallow it. exit: execs codex | 1 no task file | 3 codex not installed | 64 any argument
set -euo pipefail
[ $# -eq 0 ] || { echo "usage: codex-launch.sh (no arguments)" >&2; exit 64; }
command -v codex >/dev/null || { echo "codex not found" >&2; exit 3; }
. "$(dirname "$0")/lib.sh"; rw_load
m=$(rw_work_model); prompt=$(rw_work_prompt)
exec codex --no-daemon --sandbox workspace-write --ask-for-approval never \
  -c check_for_update_on_startup=false -c "features.hooks=$RW_CODEX_HOOKS" ${m:+--model "$m"} "$prompt"

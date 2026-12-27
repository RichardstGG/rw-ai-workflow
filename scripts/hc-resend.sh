#!/usr/bin/env bash
# usage: hc-resend.sh N TEMPLATE TASK_FILE   (run inside the main checkout or a worktree) -> prints the terminal name
# After hc-spawn.sh said "task not delivered" and the user answered the prompt: types the template's rules and the task
# into that same worker. Only a live rw_role=work terminal of this repo's issue N that runs TEMPLATE, has not started a
# turn and is idle, so it can neither answer a prompt nor interrupt or repeat work.
# exit: 0 sent, task state updated | 1 no such terminal, or not idle (nothing typed) | 64 usage
set -euo pipefail
. "$(dirname "$0")/lib.sh"; rw_load
n=${1:-} tpl=${2:-} task=${3:-}; body=$HOME/.config/herdr-core/templates/$tpl.md
[[ $n =~ ^[0-9]+$ && $tpl =~ ^rw-[a-z0-9-]+$ && -f $body && -s $task ]] || { echo "usage: hc-resend.sh N rw-TEMPLATE TASK_FILE" >&2; exit 64; }
addr=$(hc ls --json --label "rw_repo=${RW_SLUG/\//__}" --label "rw_issue=$n" --label rw_role=work --label "rw_agent=$tpl" |
  python3 -c 'import json,sys; print(next((t["address"] for t in json.load(sys.stdin).get("terminals", []) if t.get("state") == "live" and t.get("turn") == 0), ""))')
[ -n "$addr" ] || { echo "no live $tpl worker for issue $n that is still waiting for its task" >&2; exit 1; }
hc send --if idle "$addr" "$(awk 'n>=2; /^---$/{n++}' "$body")

$(cat "$task")" >/dev/null || { echo "not sent; run: hc read $addr" >&2; exit 1; }
name=$(rw_short)-$n-work
"$(dirname "$0")/task-state.sh" "$n" TERM_WORK="$name" WORKER="$tpl" >/dev/null
echo "$name"

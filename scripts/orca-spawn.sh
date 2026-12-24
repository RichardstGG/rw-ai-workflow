#!/usr/bin/env bash
# usage: orca-spawn.sh N ROLE PROGRAM [TASK_FILE]   (run inside the main checkout or a worktree) -> prints the Orca id to use
# Starts one Orca agent or terminal for issue N:
#   ROLE issue  -> an Orca worker (a chat or a terminal, as the user set for new agent tabs) in the main checkout, kept open until cleanup.sh; it reports to the caller with ask and worker_done. Prints its
#                  dispatch id. PROGRAM sonnet | opus (effort high); needs TASK_FILE. Orca starts it with permission prompts
#                  skipped, so the deny rules setup.sh installs are what limits it.
#   ROLE work   -> terminal tab in the issue's worktree. PROGRAM rw-agy-work | rw-codex | rw-claude | rw-claude-opus;
#                  needs TASK_FILE, which is copied to .tmp/rw/task.md for the worker to read
#   ROLE verify -> tab in the worktree. PROGRAM verify.sh | ci-wait.sh. Its exit code appears in <logs>/issue-N/verify.exit when it
#                  ends, its output in verify.log; the tab stays readable, and the next verify replaces a finished one
#   ROLE review -> tab in the worktree. PROGRAM rw-agy-review | rw-agy-review-lite
# Names: "<r> #N issue Claude", "<r> #N worker (agy)", "<r> #N verify", "<r> #N reviewer (agy)".
# Workers and reviewers run in terminals because their sandbox and permission flags must be passed on the command line.
# PROGRAM is limited to these names, so allowing this script never allows arbitrary commands.
# Task state gets DISPATCH=<id> (issue) or TERM_<ROLE>=<handle> (and WORKER for work).
# Codex and agy programs go through preflight.sh first, so a known startup problem is reported before a terminal exists.
# Refuses to start a second agent for a role unless Orca confirms the earlier one is gone; no clear answer counts as running.
# exit: 0 started | 1 preflight or Orca failed, or that role is or may be still running (state untouched) | 64 usage
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
. "$here/lib.sh"; rw_load
usage() { echo "usage: orca-spawn.sh N issue|work|verify|review PROGRAM [TASK_FILE]${1:+ ($1)}" >&2; exit 64; }
[ $# -ge 3 ] || usage
n=$1 role=$2 prog=$3 task=${4:-}
[[ $n =~ ^[0-9]+$ ]] || usage "N must be a number"
case "$role:$prog" in
  issue:sonnet) cmd=(--model sonnet) ;;
  issue:opus) cmd=(--model opus --effort high) ;;
  work:rw-codex) cmd=(codex-launch.sh) ;;
  work:rw-claude) cmd=(claude-launch.sh sonnet) ;;
  work:rw-claude-opus) cmd=(claude-launch.sh opus) ;;
  work:rw-agy-work) cmd=(agy-launch.sh work) ;;
  review:rw-agy-review) cmd=(agy-launch.sh review) ;;
  review:rw-agy-review-lite) cmd=(agy-launch.sh review gemini-4-neon-medium) ;;
  verify:verify.sh | verify:ci-wait.sh) cmd=("$prog") ;;
  *) usage "not a program for $role: $prog" ;;
esac
case "$role" in issue | work) [ -s "$task" ] || usage "$role needs a TASK_FILE" ;; esac
get() { ( unset "$1"; if [ -f "$RW_STATE/issue-$n.env" ]; then . "$RW_STATE/issue-$n.env"; fi; echo "${!1:-}" ); }
# field KEY...: the first of these keys that is set in the Orca JSON on stdin, wherever it is nested under result
field() { python3 -c '
import json, sys
try: r = json.load(sys.stdin)["result"]
except (ValueError, KeyError, TypeError): sys.exit(0)
if isinstance(r, dict): r = r.get("terminal") if isinstance(r.get("terminal"), dict) else r
print(next((str(r[k]) for k in sys.argv[1:] if isinstance(r, dict) and r.get(k) is not None), ""))' "$@"; }
name="$(rw_short) #$n"

if [ "$role" = issue ]; then
  name+=" issue Claude"; old=$(get DISPATCH)
  if [ -n "$old" ]; then
    cur=$(rw_dispatch "$old" 2>/dev/null) || cur=
    case "$cur" in
      *" exited") ;;
      *" live") echo "issue $n already has an open issue Claude; message it: orca orchestration send --to dispatch:$old" >&2; exit 1 ;;
      *) echo "not started: Orca cannot tell whether the issue Claude of issue $n ($old) is still running (${cur:-no answer}). Look for $name in Orca; only if it is closed for certain: $here/task-state.sh $n DISPATCH=" >&2; exit 1 ;;
    esac
  fi
  out=$(rw_orca orchestration worker-start --spec-file "$task" --task-title "$name" --worktree "path:$RW_MAIN" --agent claude "${cmd[@]}" --keep-open --json) ||
    { echo "Orca did not start $name: $out" >&2; exit 1; }
  id=$(field dispatchId <<<"$out"); [ -n "$id" ] || { echo "no dispatch id from Orca: $out" >&2; exit 1; }
  "$here/task-state.sh" "$n" DISPATCH="$id" >/dev/null
  # as a terminal (the user's setting), Orca titles it worker-task_<id>
  h=$(rw_orca orchestration worker-show --dispatch "$id" --json 2>/dev/null | field terminal || true)
  if [[ $h == term_* ]]; then rw_orca terminal rename --terminal "$h" --title "$name" >/dev/null 2>&1 || echo "warning: Orca did not name the tab $name" >&2; fi
  echo "$id"; exit 0
fi

case "$prog" in
  rw-agy-review*) name+=" reviewer (agy)" ;;
  rw-agy-work) name+=" worker (agy)" ;;
  rw-*) name+=" worker (${prog#rw-})" ;;
  *) name+=" verify" ;;
esac
wt=$(get WORKTREE)
[ -n "$wt" ] && [ -d "$wt" ] || usage "no worktree recorded for issue $n; run new-worktree.sh $n"
old=$(get "TERM_${role^^}"); vlog=$(rw_log_dir "$n")/verify
if [ "$role" = verify ] && [ -n "$old" ] && [ -s "$vlog.exit" ]; then rw_orca terminal close --terminal "$old" >/dev/null 2>&1 || true; fi
# by handle and by name: handles change when Orca restarts, and another program may have had this role
open=$(rw_orca terminal list --worktree "path:$wt" --json 2>/dev/null | python3 -c '
import json, sys
r = json.load(sys.stdin)["result"]
if r.get("truncated"): sys.exit(1)
print(*(t["handle"] for t in r["terminals"] if t.get("connected") is not False and (t["handle"] == sys.argv[1] or (t.get("title") or "").startswith(sys.argv[2]))))' "$old" "${name%% (*}" 2>/dev/null) ||
  { echo "not started: Orca did not say which terminals are open in $wt, so ${name%% (*} may still be running; check that Orca runs and shows this workspace, then try again" >&2; exit 1; }
if [ -n "$open" ]; then echo "${name%% (*} is still open; close it first: orca terminal close --terminal ${open%% *}" >&2; exit 1; fi
case "$prog" in
  rw-codex) "$here/preflight.sh" codex "$(get WORK_MODEL)" >&2 || exit 1 ;;
  rw-agy-*) "$here/preflight.sh" agy >&2 || exit 1 ;;
esac
if [ "$role" = work ]; then mkdir -p "$wt/.tmp/rw"; cp "$task" "$wt/.tmp/rw/task.md"; fi
cmd[0]=$here/${cmd[0]}
# the terminal starts from a login shell, so hand over the roots this caller uses
env=$(printf 'exec env RW_HOME=%q RW_WORKTREES=%q' "$RW_HOME" "$RW_WORKTREES")
line="$env bash$(printf ' %q' "${cmd[@]}")"
if [ "$role" = verify ]; then
  rm -f "$vlog.exit"
  # the shell at the end keeps the output on screen
  line="$env bash -o pipefail -c $(printf %q 'bash "$1" 2>&1 | tee "$2.log"; echo $? > "$2.exit"; echo "ended with exit code $(cat "$2.exit")"; exec "${SHELL:-bash}"') _ $(printf '%q ' "${cmd[0]}" "$vlog")"
fi
out=$(rw_orca terminal create --worktree "path:$wt" --title "$name" --command "$line" --keep-open --json) ||
  { echo "Orca did not open $name: $out" >&2; exit 1; }
id=$(field handle <<<"$out"); [ -n "$id" ] || { echo "no terminal handle from Orca: $out" >&2; exit 1; }
kv=("TERM_${role^^}=$id"); if [ "$role" = work ]; then kv+=("WORKER=$prog"); fi
"$here/task-state.sh" "$n" "${kv[@]}" >/dev/null
echo "$id"

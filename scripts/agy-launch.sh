#!/usr/bin/env bash
# usage: agy-launch.sh work|review [MODEL]   (started by orca-spawn.sh as rw-agy-*, in an Orca terminal in the issue's worktree)
# Builds agy's per-session settings from $PWD, then execs agy interactively under --sandbox:
#   work   -> worktree read/write plus RW_READ_ROOTS read-only; the rules and task go in with -i.
#   review -> writes origin/<base>...HEAD to $RW_LOGS/issue-N/review.diff, worktree read-only, and passes the review
#             prompt with -i; agy writes $RW_LOGS/issue-N/review.md. Both files sit outside the worktree because an agy
#             deny on the worktree also beats any allow under it, and agy's sandbox cannot reach a worktree's gitdir.
#             Review runs no commands at all (command(*) denied), so text in a diff cannot make it run one.
# Trusts the issue worktree in agy's settings first (agy asks for every new folder otherwise).
# Always denied: gh, git and orca (orca could start a terminal outside agy's sandbox).
# Web search: agy has no permission rule for search_web (it ignores one as an unknown action, so "always allow" cannot be
#   saved), so a PreToolUse hook decides: denied without a prompt, or approved when RW_AGY_SEARCH=true. The hook sits in
#   $RW_HOME/agy-hooks/<decision>, added as a read-only workspace folder for this session.
# models: work the issue's WORK_MODEL in task state, else MODEL, else $AGY_WORK_MODEL;
#   review MODEL, else $AGY_MODEL
#   (set both in config.sh; both default gemini-4-neon-high); review records the model it used
#   in $RW_LOGS/issue-N/review.model for post-review.sh.
# exit: execs agy | 1 empty diff (review) | 3 agy not installed | 64 usage
set -euo pipefail
mode=${1:-}; model=${2:-}
command -v agy >/dev/null || { echo "agy not found" >&2; exit 3; }
. "$(dirname "$0")/lib.sh"; rw_load
wt=$(git rev-parse --show-toplevel)
# Trust only the worktrees new-worktree.sh makes, so agy starts without a trust prompt; cleanup.sh drops the entry.
if [[ ($mode == work || $mode == review) && $wt == "$RW_WT"/issue-* ]]; then rw_agy_trust add "$wt"; fi
search=deny; if [ "$RW_AGY_SEARCH" = true ]; then search=auto_approve; fi
hooks=$RW_HOME/agy-hooks/$search
mkdir -p "$hooks/.agents"
python3 - "$search" > "$hooks/.agents/hooks.json" <<'PY'
import json, shlex, sys
out = {"decision": sys.argv[1]}
if sys.argv[1] == "deny": out["reason"] = "web search is off in this workflow; do not retry, report what you could not check"
hook = {"type": "command", "command": "echo " + shlex.quote(json.dumps(out))}
json.dump({"rw-search": {"PreToolUse": [{"matcher": "search_web", "hooks": [hook]}]}}, sys.stdout)
PY
# settings ALLOW DENY [DIR...]: agy skips hooks unless every workspace folder is trusted, so DIRs are trusted for this session
settings() { python3 -c 'import json,sys
a, d, wt, root, hooks, *dirs = sys.argv[1:]
s = {"permissions": {"allow": json.loads(a), "deny": json.loads(d) + [f"write_file({hooks})", "command(gh)", "command(git)", "command(orca)"]}}
if wt.startswith(root + "/issue-"): s["trustedWorkspaces"] = [wt, hooks] + dirs
print(json.dumps(s))' "$1" "$2" "$wt" "$RW_WT" "$hooks" "${@:3}"; }
case "$mode" in
  work)
    allow=$(python3 -c 'import json,os,sys; w,*ro=sys.argv[1:]; print(json.dumps([f"read_file({w})", f"write_file({w})"] + [f"read_file({d})" for d in ro if d and os.path.isdir(d)]))' "$wt" "${RW_READ_ROOTS[@]}")
    m=$(rw_work_model); model=${m:-$model}; prompt=$(rw_work_prompt)
    exec agy --model "${model:-${AGY_WORK_MODEL:-gemini-4-neon-high}}" --sandbox --add-dir "$hooks" --settings "$(settings "$allow" '[]')" -i "$prompt" ;;
  review)
    n=$(basename "$wt"); n=${n#issue-}; log=$(rw_log_dir "$n")
    git fetch -q origin "$RW_BASE"
    head=$(git rev-parse HEAD)
    git diff "origin/$RW_BASE...$head" > "$log/review.diff"
    [ -s "$log/review.diff" ] || { echo "empty diff against origin/$RW_BASE" >&2; exit 1; }
    rm -f "$log/review.md"   # a stale review must not be posted for this run
    mkdir -p "$RW_STATE"; echo "$head" > "$RW_STATE/issue-$n.reviewed"   # auto-merge.sh needs it; outside $log, which agy may write
    model=${model:-${AGY_MODEL:-gemini-4-neon-high}}; echo "$model" > "$log/review.model"
    allow=$(python3 -c 'import json,sys; w,l=sys.argv[1:]; print(json.dumps([f"read_file({w})", f"read_file({l})", f"write_file({l})"]))' "$wt" "$log")
    web=; if [ "$search" = deny ]; then web=" Do not use web search; list anything that needs an external check as unverified."; fi
    prompt="You are reviewing a pull request. The full diff (origin/$RW_BASE...HEAD) is in $log/review.diff (absolute path); read it with your file-reading tool, then read surrounding code in $wt as needed.
Do not modify files in $wt and do not run commands (no git, gh or orca).$web Stay focused: read only the files the diff touches and their direct callers. Look for correctness bugs, security issues and missing tests; skip style nits.
Write your review to $log/review.md in Traditional Chinese (Taiwan) markdown: one-line verdict, then at most 8 findings as \`- path:line — issue\` (plain path, no links).
If there is nothing worth fixing, say so in one line.
End the file with exactly one last line: VERDICT: APPROVE if nothing must be fixed before merge, otherwise VERDICT: CHANGES. Then stop."
    exec agy --model "$model" --sandbox --add-dir "$log" --add-dir "$hooks" \
      --settings "$(settings "$allow" "$(python3 -c 'import json,sys; print(json.dumps([f"write_file({sys.argv[1]})", "command(*)"]))' "$wt")" "$log")" -i "$prompt" ;;
  *) echo "usage: agy-launch.sh work|review [MODEL]" >&2; exit 64 ;;
esac

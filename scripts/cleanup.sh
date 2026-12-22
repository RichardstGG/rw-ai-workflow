#!/usr/bin/env bash
# usage: cleanup.sh N   (run inside the main checkout, after the PR is merged)
# Once ai/issue-N is in origin/<base>: ends and removes the issue's hc terminals (labels rw_repo + rw_issue),
# removes the worktree (and its agy trust entry), the local branch and the task state, then closes the issue if it is still open and drops ai:review.
# Logs are kept. Each gh call gets 30 s ($RW_GH_TIMEOUT); what GitHub did not do is printed as commands to run by hand (still exit 0).
# Not merged yet (or squash-merged): touches nothing and exits 1.
set -euo pipefail
. "$(dirname "$0")/lib.sh"; rw_load
n=${1:?issue number}; cd "$RW_MAIN"
git fetch -q --prune
git merge-base --is-ancestor "ai/issue-$n" "origin/$RW_BASE" || {
  echo "ai/issue-$n is not in origin/$RW_BASE (squash merge, or not merged yet): nothing cleaned; delete with git branch -D if sure" >&2; exit 1; }
hc ls --all --json --label "rw_repo=${RW_SLUG/\//__}" --label "rw_issue=$n" |
  python3 -c 'import json,sys; [print(t["address"], t["state"]) for t in json.load(sys.stdin).get("terminals", [])]' |
  while read -r addr st; do
    if [ "$st" = live ]; then hc kill "$addr" >/dev/null; fi
    hc rm "$addr" >/dev/null
  done
# the recorded path wins, so worktrees made before the per-repo layout still get removed
wt=$(if [ -f "$RW_STATE/issue-$n.env" ]; then . "$RW_STATE/issue-$n.env"; fi; echo "${WORKTREE:-$RW_WT/issue-$n}")
if [ -d "$wt" ]; then git worktree remove "$wt"; fi
rw_agy_trust rm "$wt"
git branch -D "ai/issue-$n"
rm -f "$RW_STATE/issue-$n.env"
echo "cleaned issue-$n (logs kept in $RW_LOGS/issue-$n)"

# GitHub last: a hanging gh must not leave local state behind
ghq() { rw_timeout "${RW_GH_TIMEOUT:-30}" gh "$@" </dev/null; }
todo=()
# a PR into a non-default base does not auto-close its issue
st=$(ghq issue view "$n" --repo "$RW_SLUG" --json state -q .state) || st=unknown
case "$st" in
  CLOSED) ;;
  unknown) todo+=("gh issue close $n --repo $RW_SLUG   # unless it is closed already") ;;
  *) ghq issue close "$n" --repo "$RW_SLUG" --comment "Merged into $RW_BASE." >/dev/null || todo+=("gh issue close $n --repo $RW_SLUG") ;;
esac
ghq issue edit "$n" --repo "$RW_SLUG" --remove-label ai:review >/dev/null || todo+=("gh issue edit $n --repo $RW_SLUG --remove-label ai:review")
if [ ${#todo[@]} -gt 0 ]; then echo "GitHub did not finish; run by hand:" >&2; printf '  %s\n' "${todo[@]}" >&2; fi

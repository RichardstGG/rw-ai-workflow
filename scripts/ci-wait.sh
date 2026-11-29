#!/usr/bin/env bash
# usage: ci-wait.sh   (run inside an issue worktree, as: hc-spawn.sh N verify "bash <this dir>/ci-wait.sh")
# Waits for CI on the issue's PR (PR= in task state) at the pushed HEAD.
# No check shows up within RW_CI_GRACE seconds (default 180) -> passed: the workflows' paths filters skipped this change.
# A failed check: the failed jobs' logs go to <logs>/issue-N/ci-failed.log, and the script prints that path.
# exit: 0 every check passed, or none ran | 1 a check failed, or the PR head is not HEAD | 64 no PR recorded
set -euo pipefail
. "$(dirname "$0")/lib.sh"; rw_load
n=$(rw_issue)
pr=$( PR=; if [ -f "$RW_STATE/issue-$n.env" ]; then . "$RW_STATE/issue-$n.env"; fi; echo "${PR:-}" )
[ -n "$pr" ] || { echo "no PR in task state for issue $n" >&2; exit 64; }
head=$(git rev-parse HEAD); grace=${RW_CI_GRACE:-180}; t=0
# wait until GitHub sees the pushed commit and has registered its checks
while :; do
  read -r oid count < <(gh pr view "$pr" --json headRefOid,statusCheckRollup -q '"\(.headRefOid) \(.statusCheckRollup | length)"')
  if [ "$oid" = "$head" ] && [ "$count" -gt 0 ]; then break; fi
  if [ $t -ge "$grace" ]; then
    if [ "$oid" != "$head" ]; then echo "PR head is $oid, not the pushed $head" >&2; exit 1; fi
    echo "no CI checks on $head after ${grace}s (paths filters): treated as passed"; echo "CI OK"; exit 0
  fi
  sleep 10; t=$((t + 10))
done
if gh pr checks "$pr" --watch --interval 30; then echo "CI OK"; exit 0; fi
log=$(rw_log_dir "$n")/ci-failed.log; : > "$log"
gh pr checks "$pr" --json bucket,name,link -q '.[] | select(.bucket == "fail") | "\(.name)\t\(.link)"' |
while IFS=$'\t' read -r name link; do
  if [[ $link =~ /actions/runs/([0-9]+) ]]; then
    echo "=== $name" >> "$log"; gh run view "${BASH_REMATCH[1]}" --repo "$RW_SLUG" --log-failed >> "$log" 2>&1 || true
  else echo "=== $name $link (not a GitHub Actions run; open the link)" >> "$log"; fi
done
echo "CI FAILED: failed job logs in $log"; tail -n 60 "$log"
exit 1

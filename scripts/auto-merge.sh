#!/usr/bin/env bash
# usage: auto-merge.sh [N] [--verify FILE]   (after the agy review; inside the issue worktree, or anywhere in the repo with N)
# Merges the issue's PR (PR= in task state) only when every gate holds; otherwise merges nothing and lists each failure.
# Gates: RW_AUTO_MERGE=true; issue not labelled ai:human-review; no changed file (a rename counts as both names) matches
#   RW_HUMAN_REVIEW (bash globs, * crosses /); the last VERDICT in the agy review is APPROVE, and that review was of the PR head
#   (agy-launch.sh records it); no PR check failed or is still running; RW_VERIFY=host: verify.sh passed on the PR head's exact
#   content (it records the tree), RW_VERIFY=ci: at least one PR check succeeded;
#   PR head is this worktree's HEAD and the worktree is clean; PR is not a draft and does not conflict.
# This is the workflow's only `gh pr merge`; Claude's own `gh pr merge` stays denied, so the gates cannot be skipped.
# --verify FILE: after the merge, posts FILE (manual-verification items) to the open ai:verify issue 待人工驗證, creating it if missing.
# exit: 0 merged | 2 a gate failed (nothing merged) | 64 usage, or no PR in task state
set -euo pipefail
. "$(dirname "$0")/lib.sh"; rw_load
if [[ ${1:-} =~ ^[0-9]+$ ]]; then
  wt=$(if [ -f "$RW_STATE/issue-$1.env" ]; then . "$RW_STATE/issue-$1.env"; fi; echo "${WORKTREE:-}")
  [ -d "$wt" ] || { echo "no worktree recorded for issue $1" >&2; exit 64; }
  cd "$wt"; shift
fi
verify=
case "${1:-}" in
  --verify) verify=${2:-}; [ -f "$verify" ] || { echo "usage: auto-merge.sh [N] [--verify FILE] (no file: $verify)" >&2; exit 64; } ;;
  "") ;;
  *) echo "usage: auto-merge.sh [N] [--verify FILE]" >&2; exit 64 ;;
esac
n=$(rw_issue)
pr=$( PR=; if [ -f "$RW_STATE/issue-$n.env" ]; then . "$RW_STATE/issue-$n.env"; fi; echo "${PR:-}" )
[ -n "$pr" ] || { echo "no PR in task state for issue $n" >&2; exit 64; }

# every lookup is captured first, so a failing gh/git aborts the script instead of passing a gate
fail=()
[ "$RW_AUTO_MERGE" = true ] || fail+=("auto-merge is off for this repo (RW_AUTO_MERGE=$RW_AUTO_MERGE in $RW_PROJECT/config.sh)")
labels=$(gh issue view "$n" --repo "$RW_SLUG" --json labels -q '.labels[].name')
if grep -qx 'ai:human-review' <<<"$labels"; then fail+=("issue #$n is labelled ai:human-review"); fi
git fetch -q origin "$RW_BASE"
# -z: names come unquoted; --no-renames: the old name is listed too; wait: git's exit code
mapfile -d '' -t changed < <(git diff --name-only -z --no-renames "origin/$RW_BASE...HEAD"); wait $!
for f in "${changed[@]}"; do
  for pat in "${RW_HUMAN_REVIEW[@]}"; do
    # shellcheck disable=SC2053  # $pat is a glob on purpose
    if [[ $f == $pat ]]; then fail+=("$f needs a human review (RW_HUMAN_REVIEW: $pat)"); break; fi
  done
done
review=$RW_LOGS/issue-$n/review.md
v=$(grep -oE 'VERDICT: *(APPROVE|CHANGES)' "$review" 2>/dev/null | tail -1 || true)
[[ $v == *APPROVE ]] || fail+=("agy has not approved (${v:-no verdict in $review})")
pr_state=$(gh pr view "$pr" --json headRefOid,isDraft,mergeable,statusCheckRollup -q \
  '[.statusCheckRollup[] | (.conclusion // .state) // ""] as $c | "\(.headRefOid) \(.isDraft) \(.mergeable) \($c | map(select(IN("SUCCESS","SKIPPED","NEUTRAL") | not)) | length) \($c | map(select(. == "SUCCESS")) | length)"')
read -r oid draft mergeable notok passed <<<"$pr_state"
head=$(git rev-parse HEAD); tree=$(git rev-parse 'HEAD^{tree}'); dirty=$(git status --porcelain)
reviewed=$(cat "$RW_STATE/issue-$n.reviewed" 2>/dev/null || true); verified=$(cat "$RW_STATE/issue-$n.verified" 2>/dev/null || true)
[ -n "$reviewed" ] && [ "$reviewed" = "$oid" ] || fail+=("agy reviewed ${reviewed:-no recorded commit}, not the PR head $oid (run the review again)")
[ "$notok" = 0 ] || fail+=("$notok CI check(s) failed or still running")
case "$RW_VERIFY" in
  host) [ "$verified" = "$tree" ] || fail+=("host verify has not passed for the content of $head (run verify.sh in the clean worktree)") ;;
  ci) [ "${passed:-0}" -gt 0 ] || fail+=("no CI check passed on the PR (RW_VERIFY=ci)") ;;
  *) fail+=("RW_VERIFY must be host or ci, got '$RW_VERIFY'") ;;
esac
[ "$oid" = "$head" ] || fail+=("PR head $oid is not this worktree's HEAD (push first, or it changed after the review)")
[ -z "$dirty" ] || fail+=("worktree has uncommitted changes")
[ "$draft" = false ] || fail+=("PR is a draft")
[ "$mergeable" != CONFLICTING ] || fail+=("PR conflicts with $RW_BASE")
if [ ${#fail[@]} -gt 0 ]; then echo "not merged:"; printf -- '- %s\n' "${fail[@]}"; exit 2; fi

gh pr merge "$pr" --merge --match-head-commit "$oid"
echo "merged $pr"
if [ -n "$verify" ] && grep -q '[^[:space:]]' "$verify"; then
  {
    t=$(gh issue list --repo "$RW_SLUG" --label ai:verify --state open --json number -q '.[0].number')
    [ -n "$t" ] || t=$(gh issue create --repo "$RW_SLUG" --title 待人工驗證 --label ai:verify \
      --body "Manual checks for PRs merged by rw-herdr-workflow, one comment per PR. Close when all are checked." | sed 's#.*/##')
    printf '#%s %s\n\n%s\n' "$n" "$pr" "$(cat "$verify")" | gh issue comment "$t" --repo "$RW_SLUG" --body-file -
    echo "verify items posted to issue #$t"
  } || echo "warning: merged, but the verify items were not posted; post $verify by hand" >&2
fi

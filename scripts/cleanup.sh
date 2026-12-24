#!/usr/bin/env bash
# usage: cleanup.sh N   (run inside the main checkout, after the PR is merged)
# Once ai/issue-N is in origin/<base>: closes the issue Claude's chat and every Orca terminal in the issue's worktree,
# removes the worktree (and its agy trust entry), the local branch and the task state, then closes the issue if it is still open and drops ai:review.
# Logs are kept. Each gh call gets 30 s ($RW_GH_TIMEOUT); what GitHub did not do is printed as commands to run by hand (still exit 0).
# Not merged yet (or squash-merged), or the worktree or one of its submodules holds work that exists nowhere else: touches nothing and exits 1.
# After a partial failure, fix the cause and run it again: the branch goes last, so until then every step is repeated or skipped.
set -euo pipefail
. "$(dirname "$0")/lib.sh"; rw_load
n=${1:?issue number}; cd "$RW_MAIN"
git fetch -q --prune
git merge-base --is-ancestor "ai/issue-$n" "origin/$RW_BASE" || {
  echo "ai/issue-$n is not in origin/$RW_BASE (squash merge, or not merged yet): nothing cleaned; delete with git branch -D if sure" >&2; exit 1; }
# the recorded path wins, so worktrees made before the per-repo layout still get removed
wt=$(if [ -f "$RW_STATE/issue-$n.env" ]; then . "$RW_STATE/issue-$n.env"; fi; echo "${WORKTREE:-$RW_WT/issue-$n}")
stop() { echo "$1: worktree not removed; deal with it, then run cleanup.sh $n again" >&2; exit 1; }
# on_remote GITDIR COMMIT: asks the submodule's remote itself (a pinned commit need not be on any branch we track)
on_remote() {
  local p rc=0; p=$(mktemp -d)
  git init -q --bare "$p" && git -C "$p" fetch -q --depth 1 "$(git --git-dir="$1" --work-tree="$1" remote get-url origin)" "$2" 2>/dev/null || rc=1
  rm -rf "$p"; return $rc
}
# wt_safe: exits unless everything in $wt is committed and pushed; sets gd to its git dir, where its submodules' repos live too
wt_safe() {
  local dirty head repos d tips t new
  gd=$(git -C "$wt" rev-parse --absolute-git-dir 2>/dev/null) && [[ $gd == "$(git rev-parse --path-format=absolute --git-common-dir)"/worktrees/* ]] ||
    stop "$wt is not a worktree of this repo (left by an interrupted removal? check it and delete it by hand)"
  dirty=$(git -C "$wt" status --porcelain --ignore-submodules=none) && [ -z "$dirty" ] || stop "uncommitted changes in $wt: $dirty"
  head=$(git -C "$wt" rev-parse HEAD) && git merge-base --is-ancestor "$head" "origin/$RW_BASE" || stop "$wt is on a commit that is not in origin/$RW_BASE"
  [ -d "$gd/modules" ] || return 0
  repos=$(find "$gd/modules" -type d -name objects -prune) || stop "cannot list the submodules of $wt"
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    d=${d%/objects}
    # --work-tree: the recorded one is gone when the branch removed the submodule
    tips=$(git --git-dir="$d" --work-tree="$d" rev-parse HEAD && git --git-dir="$d" --work-tree="$d" for-each-ref --format='%(objectname)' refs/heads refs/stash) || stop "cannot read submodule $d"
    for t in $tips; do
      new=$(git --git-dir="$d" --work-tree="$d" rev-list -1 "$t" --not --remotes) || stop "cannot read submodule $d"
      [ -z "$new" ] || on_remote "$d" "$t" || stop "submodule commit or stash $t in $d is not on its remote"
    done
  done <<<"$repos"
}
if [ -d "$wt" ]; then wt_safe; fi   # before the terminals go
id=$(if [ -f "$RW_STATE/issue-$n.env" ]; then . "$RW_STATE/issue-$n.env"; fi; echo "${DISPATCH:-}")
if [ -n "$id" ]; then
  gone="if its chat is closed for certain, run task-state.sh $n DISPATCH="
  cur=$(rw_dispatch "$id") || stop "Orca does not know the issue Claude ($id); $gone"
  read -r id stage _ <<<"$cur"
  # a finished one is only kept open for reading; one that never reported may still be working
  if [ "$stage" = settled ]; then verb=worker-release; else verb=worker-stop; fi
  rw_orca orchestration $verb --dispatch "$id" --json >/dev/null || stop "Orca could not close the issue Claude ($id); $gone"
fi
if [ -d "$wt" ]; then
  rw_orca terminal close --worktree "path:$wt" --all --json >/dev/null || stop "Orca could not confirm that every terminal in $wt ended"
fi
if [ -d "$wt" ]; then
  wt_safe   # again: a terminal may have written until it was killed
  # git removes a worktree with initialised submodules only with --force
  if [ -d "$gd/modules" ]; then git worktree remove --force "$wt"; else git worktree remove "$wt"; fi
fi
rw_agy_trust rm "$wt"
rm -f "$RW_STATE/issue-$n".{env,reviewed,verified}
git branch -D "ai/issue-$n"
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

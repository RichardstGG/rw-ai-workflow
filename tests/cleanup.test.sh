. "$(dirname "$0")/helpers.sh"

repo=$(mkrepo alice RoadScope); cd "$repo"
git branch ai/issue-101   # at origin/main, so it counts as merged
"$S/task-state.sh" 101 TERM_ISSUE=roadscope-101 >/dev/null
state=$HOME/automation/task-state/alice__RoadScope/issue-101.env

agyset=$HOME/.gemini/antigravity-cli/settings.json; wt101=$HOME/worktree/alice__RoadScope/issue-101
mkdir -p "$(dirname "$agyset")"; printf '{"trustedWorkspaces":["/keep","%s"]}' "$wt101" > "$agyset"
export HC_LS_OUT='{"terminals":[{"address":"t4","name":"roadscope-101","state":"live"},{"address":"t5","name":"roadscope-101-verify","state":"finished"}]}'
code=0; "$S/cleanup.sh" 101 >/dev/null 2>&1 || code=$?
log=$(cat "$STUB_LOG")
check "merged: exit 0" "$code" 0
check_has "lists only this repo's issue" "$log" "hc ls --all --json --label rw_repo=alice__RoadScope --label rw_issue=101"
check "kills only live terminals" "$(grep -c '^hc kill' <<<"$log")" 1
check_has "kills the live one" "$log" "hc kill t4"
check "removes every terminal" "$(grep -c '^hc rm' <<<"$log")" 2
check "agy trust entry dropped" "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["trustedWorkspaces"])' "$agyset")" "['/keep']"
check "state removed" "$([ -e "$state" ] && echo yes || echo no)" no
check_has "closes the issue" "$log" "gh issue close 101 --repo alice/RoadScope"
check_has "drops ai:review" "$log" "gh issue edit 101 --repo alice/RoadScope --remove-label ai:review"

# gh failing must not abort the cleanup
git branch ai/issue-104; : > "$STUB_LOG"
code=0; GH_ISSUE_RC=1 HC_LS_OUT='{"terminals":[]}' "$S/cleanup.sh" 104 >/dev/null 2>&1 || code=$?
check "gh fails: still exit 0" "$code" 0

# Review Focus 5: nothing to clean in hc
git branch ai/issue-102; : > "$STUB_LOG"
code=0; HC_LS_OUT='{"terminals":[]}' "$S/cleanup.sh" 102 >/dev/null 2>&1 || code=$?
check "no terminals: exit 0" "$code" 0
check_lacks "no terminals: nothing killed or removed" "$(cat "$STUB_LOG")" "hc kill"

# not merged yet: leave its terminals and worktree alone
git switch -q -c ai/issue-103 && git commit -q --allow-empty -m wip && git switch -q main
mkdir -p "$T/wt103"; "$S/task-state.sh" 103 WORKTREE="$T/wt103" >/dev/null; : > "$STUB_LOG"
code=0; "$S/cleanup.sh" 103 >/dev/null 2>&1 || code=$?
check "unmerged: exit 1" "$code" 1
check_lacks "unmerged: terminals untouched" "$(cat "$STUB_LOG")" "hc kill"
check "unmerged: worktree kept" "$([ -d "$T/wt103" ] && echo yes || echo no)" yes

# initialised submodules: git refuses a plain `worktree remove`
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=protocol.file.allow GIT_CONFIG_VALUE_0=always
lib=$(mkrepo alice lib)
git submodule --quiet add "$T/remotes/alice/lib.git" lib; git commit -qm lib; git push -q origin main
export HC_LS_OUT='{"terminals":[{"address":"t9","state":"live"}]}'
sub() { w=$HOME/worktree/alice__RoadScope/issue-$1; git worktree add -q -b "ai/issue-$1" "$w"; git -C "$w" submodule --quiet update --init; "$S/task-state.sh" "$1" WORKTREE="$w" >/dev/null; touch "$(dirname "$state")/issue-$1".{reviewed,verified}; }
clean() { : > "$STUB_LOG"; code=0; out=$("$S/cleanup.sh" "$1" 2>&1) || code=$?; log=$(cat "$STUB_LOG"); }
left() { echo "$([ -d "$HOME/worktree/alice__RoadScope/issue-$1" ] && echo wt) $(git branch --list "ai/issue-$1" | tr -d ' +*') $(cd "$(dirname "$state")"; echo $(ls | grep "^issue-$1\."))"; }
# kept DESC N REASON: refused before anything was touched
kept() { check "$1: exit 1" "$code" 1; check_has "$1: reason" "$out" "$3"; check_lacks "$1: terminals untouched" "$log" "hc kill"; check "$1: all kept" "$(left "$2")" "wt ai/issue-$2 issue-$2.env issue-$2.reviewed issue-$2.verified"; }

sub 109; "$S/task-state.sh" 109 DISPATCH=ctx_1 >/dev/null; clean 109; kept "started by rw-orca-workflow" 109 "rw-orca-workflow (Orca)"
"$S/task-state.sh" 109 DISPATCH= TERM_WORK=roadscope-109-work >/dev/null; clean 109; check "an hc name: cleaned" "$code" 0

sub 110; clean 110
check "submodule: exit 0" "$code" 0
check "submodule: worktree, branch and state gone" "$(left 110)" "  "

sub 111; echo x > "$w/new.txt"; clean 111; kept "uncommitted file" 111 "new.txt"
rm "$w/new.txt"; echo x > "$w/lib/new.txt"; clean 111; kept "uncommitted file in the submodule" 111 "lib"
rm "$w/lib/new.txt"; git -C "$w/lib" commit -q --allow-empty -m local
c=$(git -C "$w/lib" rev-parse HEAD); clean 111; kept "submodule moved to a new commit" 111 "lib"
git -C "$w/lib" branch keep; git -C "$w/lib" checkout -q "$(git rev-parse HEAD:lib)"
clean 111; kept "unpushed commit on a submodule branch" 111 "$c"
git -C "$w/lib" push -q origin keep:refs/changes/1 2>/dev/null
clean 111; check "pushed under a ref we do not track: cleaned" "$code$(left 111)" "0  "

sub 112; echo x > "$w/lib/f"; git -C "$w/lib" add f; git -C "$w/lib" stash -q; clean 112; kept "stash in the submodule" 112 "not on its remote"
git -C "$w/lib" stash drop -q
git -C "$w" checkout -q --detach; git -C "$w" commit -q --allow-empty -m detached; clean 112; kept "commit outside the branch" 112 "not in origin/main"
git -C "$w" checkout -q ai/issue-112
# a partial failure (the branch cannot be deleted, then the worktree cannot be removed) can be run again
git worktree lock "$w"; clean 112
check "locked: fails, branch and state kept" "$code $(left 112)" "128 wt ai/issue-112 issue-112.env issue-112.reviewed issue-112.verified"
git worktree unlock "$w"; clean 112
check "run again: done" "$code$(left 112)" "0  "
sub 115; c=$(git -C "$w/lib" commit -q --allow-empty -m lost; git -C "$w/lib" branch lost; git -C "$w/lib" rev-parse HEAD)
git -C "$w" rm -qf lib; git -C "$w" commit -qm 'drop lib'; git push -q origin ai/issue-115:main; clean 115
kept "unpushed commit in a submodule the branch removed" 115 "$c"
git --git-dir="$(git -C "$w" rev-parse --absolute-git-dir)/modules/lib" --work-tree="$w" push -q origin lost; clean 115
check "removed submodule, commit pushed: done" "$code$(left 115)" "0  "
sub 113; git worktree remove --force "$w"; git switch -q ai/issue-113; clean 113
check "branch checked out elsewhere: fails, branch kept" "$((code != 0)) $(git branch --list ai/issue-113 | tr -d ' *')" "1 ai/issue-113"
git switch -q main; clean 113; check "run again after a failed branch delete: done" "$code$(left 113)" "0  "
# a directory git no longer knows is never deleted
git branch ai/issue-114; mkdir -p "$HOME/worktree/alice__RoadScope/issue-114/x"; clean 114
check "leftover directory: exit 1, kept" "$code $(left 114)" "1 wt ai/issue-114 "
check_has "leftover directory: says what to do" "$out" "not a worktree of this repo"

# gh double whose answers depend on the subcommand; HANG names the one that never answers
mkdir -p "$T/bin"; cat > "$T/bin/gh" <<'GH'
#!/usr/bin/env bash
echo "gh $*" >> "$STUB_LOG"
[ "$2" != "${HANG:-}" ] || exec sleep 20
if [ "$2" = view ]; then echo "$STATE"; fi
GH
chmod +x "$T/bin/gh"; export PATH="$T/bin:$PATH" HC_LS_OUT='{"terminals":[]}'
clean() { git branch "ai/issue-$1"; "$S/task-state.sh" "$1" WORKER=x >/dev/null; : > "$STUB_LOG"; code=0; out=$("$S/cleanup.sh" "$1" 2>&1) || code=$?; log=$(cat "$STUB_LOG"); }
STATE=CLOSED clean 105
check_lacks "already closed: no close request" "$log" "issue close"
check_has "already closed: label still dropped" "$log" "--remove-label ai:review"
check_lacks "already closed: nothing left to do" "$out" "by hand"
SECONDS=0; STATE=OPEN HANG=close RW_GH_TIMEOUT=1 clean 106
check "gh hangs: ends within the limit" "$((SECONDS < 15))" 1
check "gh hangs: exit 0" "$code" 0
check "gh hangs: state removed" "$([ -e "$(dirname "$state")/issue-106.env" ] && echo yes || echo no)" no
check_has "gh hangs: says what to run" "$out" "gh issue close 106 --repo alice/RoadScope"
check_has "gh hangs: label handled separately" "$log" "issue edit 106"
check_lacks "gh hangs: label is not left to do" "$out" "gh issue edit"

finish

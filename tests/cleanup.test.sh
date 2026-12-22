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

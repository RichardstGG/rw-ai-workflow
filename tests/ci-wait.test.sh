. "$(dirname "$0")/helpers.sh"

# gh double that understands the calls ci-wait.sh makes (gh itself applies -q, so outputs are post-filter)
mkdir -p "$T/bin"; cat > "$T/bin/gh" <<'GH'
#!/usr/bin/env bash
echo "gh $*" >> "$STUB_LOG"
case "$1 $2" in
  "pr view") echo "$VIEW_OUT" ;;
  "pr checks") if [[ " $* " == *" --watch "* ]]; then exit "${WATCH_RC:-0}"; fi; printf '%b' "${BAD:-}" ;;
  "run view") echo "failed log of run $3" ;;
esac
GH
chmod +x "$T/bin/gh"; export PATH="$T/bin:$PATH" RW_CI_GRACE=0

repo=$(mkrepo alice RoadScope); cd "$repo"
wt=$T/wt/issue-7; git worktree add -q -b ai/issue-7 "$wt"
head=$(git -C "$wt" rev-parse HEAD); pr=https://github.com/alice/RoadScope/pull/9
log=$HOME/automation/logs/alice__RoadScope/issue-7/ci-failed.log
wait_ci() { : > "$STUB_LOG"; code=0; out=$(cd "$wt" && "$S/ci-wait.sh" 2>&1) || code=$?; }

wait_ci
check "no PR recorded: usage error" "$code" 64
(cd "$wt" && "$S/task-state.sh" 7 PR=$pr >/dev/null)

VIEW_OUT="$head 3" wait_ci
check "checks pass: exit 0" "$code" 0
check_has "checks pass: watched" "$(cat "$STUB_LOG")" "gh pr checks $pr --watch"
check_has "checks pass: buckets judged after the watch" "$(cat "$STUB_LOG")" "gh pr checks $pr --json bucket,name,link"

# #18: --watch exits 0 although a check was cancelled
VIEW_OUT="$head 2" BAD='cancel\tsmoke\thttps://github.com/alice/RoadScope/actions/runs/77/job/1\n' wait_ci
check "a check was cancelled: exit 1" "$code" 1
check_has "cancelled check named in the log" "$(cat "$log")" "smoke cancelled, needs a rerun"
check_lacks "cancelled check: no failed-log fetch" "$(cat "$STUB_LOG")" "gh run view"

VIEW_OUT="$head 2" BAD='pending\tslow\thttps://ci.example/s\n' wait_ci
check "a check still pending after the watch: exit 1" "$code" 1
check_has "pending check named in the log" "$(cat "$log")" "slow not finished (pending)"

VIEW_OUT="$head 0" wait_ci
check "no checks ran (paths filter): exit 0" "$code" 0
check_lacks "no checks ran: nothing watched" "$(cat "$STUB_LOG")" "--watch"

VIEW_OUT="0000000 2" wait_ci
check "PR head is not the pushed commit: exit 1" "$code" 1

VIEW_OUT="$head 2" WATCH_RC=1 BAD='fail\ttest\thttps://github.com/alice/RoadScope/actions/runs/123/job/456\nfail\text\thttps://ci.example/x\n' wait_ci
check "a check failed: exit 1" "$code" 1
check_has "failed run log fetched" "$(cat "$STUB_LOG")" "gh run view 123 --repo alice/RoadScope --log-failed"
check_has "failed log saved" "$(cat "$log")" "failed log of run 123"
check_has "non-Actions check named" "$(cat "$log")" "ext https://ci.example/x"
check_has "points at the log" "$out" "$log"

finish

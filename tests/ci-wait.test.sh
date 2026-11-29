. "$(dirname "$0")/helpers.sh"

# gh double that understands the calls ci-wait.sh makes (gh itself applies -q, so outputs are post-filter)
mkdir -p "$T/bin"; cat > "$T/bin/gh" <<'GH'
#!/usr/bin/env bash
echo "gh $*" >> "$STUB_LOG"
case "$1 $2" in
  "pr view") echo "$VIEW_OUT" ;;
  "pr checks") if [[ " $* " == *" --watch "* ]]; then exit "${WATCH_RC:-0}"; fi; printf '%b\n' "$FAILED" ;;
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

VIEW_OUT="$head 0" wait_ci
check "no checks ran (paths filter): exit 0" "$code" 0
check_lacks "no checks ran: nothing watched" "$(cat "$STUB_LOG")" "--watch"

VIEW_OUT="0000000 2" wait_ci
check "PR head is not the pushed commit: exit 1" "$code" 1

VIEW_OUT="$head 2" WATCH_RC=1 FAILED='test\thttps://github.com/alice/RoadScope/actions/runs/123/job/456\next\thttps://ci.example/x' wait_ci
check "a check failed: exit 1" "$code" 1
check_has "failed run log fetched" "$(cat "$STUB_LOG")" "gh run view 123 --repo alice/RoadScope --log-failed"
check_has "failed log saved" "$(cat "$log")" "failed log of run 123"
check_has "non-Actions check named" "$(cat "$log")" "ext https://ci.example/x"
check_has "points at the log" "$out" "$log"

finish

. "$(dirname "$0")/helpers.sh"

repo=$(mkrepo alice RoadScope); cd "$repo"
state=$HOME/automation/task-state/alice__RoadScope/issue-101.env
echo "Implement issue 101" > "$T/task.md"
export HC_RUN_OUT='{"first_message":{"sent":true}}'
mkdir -p "$HOME/.gemini/antigravity-cli/cache"; echo '{"onboardingComplete": true}' > "$HOME/.gemini/antigravity-cli/cache/onboarding.json"
last_run() { grep '^hc run ' "$STUB_LOG" | tail -1; }

out=$("$S/hc-spawn.sh" 101 issue "claude --model sonnet" "$T/task.md")
run=$(last_run)
check "issue: prints the terminal name" "$out" roadscope-101
check_has "issue: name" "$run" "--name roadscope-101 "
check_has "issue: outlives its parent" "$run" "--outlive-parent"
check_has "issue: runs in the main checkout" "$run" "--cwd $repo "
check_has "issue: role label" "$run" "--label rw_role=issue"
check_has "issue: repo label" "$run" "--label rw_repo=alice__RoadScope"
check_has "issue: agent label is the program" "$run" "--label rw_agent=claude"
check_has "issue: program args then task last" "$run" "claude --model sonnet Implement issue 101"
check_has "issue: state records the terminal" "$(cat "$state")" "TERM_ISSUE=roadscope-101"

# plain program: task goes in as argv, hc run reports no first_message
rm "$state"
out=$(HC_RUN_OUT='{"address":"t30","agent":"claude","state":"live","turn":0}' \
  "$S/hc-spawn.sh" 101 issue "claude --model sonnet" "$T/task.md")
check "issue without first_message: prints the terminal name" "$out" roadscope-101
check_has "issue without first_message: state records the terminal" "$(cat "$state")" "TERM_ISSUE=roadscope-101"

rm "$state"
"$S/hc-spawn.sh" 101 issue "claude --model opus --effort high" "$T/task.md" >/dev/null; run=$(last_run)
check_has "issue on Opus: program args then task last" "$run" "claude --model opus --effort high Implement issue 101"

code=0; "$S/hc-spawn.sh" 101 work rw-codex "$T/task.md" >/dev/null 2>"$T/err" || code=$?
check "work without a worktree: usage error" "$code" 64

mkdir -p "$T/wt"; "$S/task-state.sh" 101 WORKTREE="$T/wt" >/dev/null
out=$("$S/hc-spawn.sh" 101 work rw-codex "$T/task.md"); run=$(last_run)
check "work: prints the terminal name" "$out" roadscope-101-work
check_has "work: runs in the worktree" "$run" "--cwd $T/wt "
check_lacks "work: ends with its parent" "$run" "--outlive-parent"
check_has "work: state records the worker" "$(cat "$state")" "WORKER=rw-codex"
check_has "work: state records the terminal" "$(cat "$state")" "TERM_WORK=roadscope-101-work"

HC_RUN_OUT='{}' "$S/hc-spawn.sh" 101 verify "bash $S/verify.sh" >/dev/null; run=$(last_run)
check_has "verify: no exit note" "$run" "--no-notify"
check_lacks "verify: kept for hc read" "$run" "--rm"
check_has "verify: no task appended" "$run" "bash $S/verify.sh"
HC_RUN_OUT='{}' "$S/hc-spawn.sh" 101 verify "bash $S/ci-wait.sh" >/dev/null; run=$(last_run)
check_has "verify: ci-wait allowed" "$run" "bash $S/ci-wait.sh"

# Review Focus 1: task not delivered
rm "$state"; "$S/task-state.sh" 101 WORKTREE="$T/wt" >/dev/null
code=0
HC_RUN_OUT='{"address":"t9","first_message":{"sent":false,"reason":"not_ready"}}' \
  "$S/hc-spawn.sh" 101 work rw-codex "$T/task.md" >/dev/null 2>"$T/err" || code=$?
check "undelivered task: exit 1" "$code" 1
check_has "undelivered task: says how to inspect" "$(cat "$T/err")" "hc read roadscope-101-work"
check_lacks "undelivered task: no state" "$(cat "$state")" "TERM_WORK"

before=$(cat "$state")
for response in '{"address":"t9"}' '{"first_message":null}' 'not json' '[]' \
  '{"first_message":{}}' '{"first_message":{"sent":"True"}}' '' '{"first_message":{"sent":1}}'; do
  code=0
  HC_RUN_OUT="$response" "$S/hc-spawn.sh" 101 work rw-codex "$T/task.md" >/dev/null 2>"$T/err" || code=$?
  check "$response: exit 1" "$code" 1
  check "$response: delivery hint" "$(cat "$T/err")" "task not delivered to roadscope-101-work; run: hc read roadscope-101-work"
  check "$response: state unchanged" "$(cat "$state")" "$before"
done

for role in verify review; do
  case "$role" in
    verify) command="bash $S/verify.sh" ;;
    review) command=rw-agy-review-lite ;;
  esac
  for response in '{"address":"t9","first_message":null}' 'not json'; do
    code=0
    HC_RUN_OUT="$response" "$S/hc-spawn.sh" 101 "$role" "$command" >/dev/null 2>"$T/err" || code=$?
    check "$role response '$response': exit 1" "$code" 1
    check "$role response '$response': delivery hint" "$(cat "$T/err")" "task not delivered to roadscope-101-$role; run: hc read roadscope-101-$role"
    check "$role response '$response': state unchanged" "$(cat "$state")" "$before"
  done
done

# Review Focus 3: hc run fails (e.g. name taken)
before=$(cat "$state"); code=0
HC_RUN_RC=1 "$S/hc-spawn.sh" 101 work rw-codex "$T/task.md" >/dev/null 2>&1 || code=$?
check "hc run fails: exit 1" "$code" 1
check "hc run fails: state unchanged" "$(cat "$state")" "$before"

code=0; "$S/hc-spawn.sh" '#101' issue claude >/dev/null 2>&1 || code=$?
check "non-numeric issue: usage error" "$code" 64
code=0; "$S/hc-spawn.sh" 101 boss claude >/dev/null 2>&1 || code=$?
check "unknown role: usage error" "$code" 64

# only the workflow's own programs: an allowed hc-spawn.sh must not run arbitrary commands
for bad in "work|gh pr merge 5" "verify|bash -c x" "issue|bash" "issue|claude --model opus" "issue|claude --model fable" "review|codex" "work|rw-codex; rm -rf x" "verify|bash /other/verify.sh" "verify|bash /other/ci-wait.sh"; do
  : > "$STUB_LOG"; code=0; "$S/hc-spawn.sh" 101 "${bad%%|*}" "${bad#*|}" >/dev/null 2>&1 || code=$?
  check "refuses ${bad%%|*} '${bad#*|}'" "$code" 64
  check "refuses ${bad%%|*} '${bad#*|}': no hc run" "$(grep -c '^hc run' "$STUB_LOG" || true)" 0
done
out=$(HC_RUN_OUT='{"address":"t9"}' "$S/hc-spawn.sh" 101 review rw-agy-review-lite)
check "review template allowed" "$out" roadscope-101-review
check_has "missing first_message: records the terminal" "$(cat "$state")" "TERM_REVIEW=roadscope-101-review"

# an issue that rw-orca-workflow started: its Orca agents are invisible here
f=${state/101/103}
for own in DISPATCH=ctx_1 TERM_WORK=term_1; do
  rm -f "$f"; "$S/task-state.sh" 103 WORKTREE="$T/wt" "$own" >/dev/null; before=$(cat "$f")
  for a in "issue|claude --model sonnet" "work|rw-codex" "verify|bash $S/verify.sh" "review|rw-agy-review"; do
    : > "$STUB_LOG"; code=0; "$S/hc-spawn.sh" 103 "${a%%|*}" "${a#*|}" "$T/task.md" >/dev/null 2>"$T/err" || code=$?
    check "Orca issue ($own), ${a%%|*}: exit 1" "$code" 1; check "Orca issue ($own), ${a%%|*}: hc not called" "$(cat "$STUB_LOG")" ""
  done
  check "Orca issue ($own): state unchanged" "$(cat "$f")" "$before"
  check_has "Orca issue ($own): says how to clear it" "$(cat "$T/err")" "task-state.sh 103 ${own%%=*}= "
done
"$S/task-state.sh" 103 TERM_WORK= >/dev/null; code=0; "$S/hc-spawn.sh" 103 work rw-codex "$T/task.md" >/dev/null 2>&1 || code=$?
check "Orca issue, handle cleared: starts" "$code" 0

# preflight problems stop the launch before any terminal exists
: > "$STUB_LOG"; code=0
HC_EXEC_RC=1 "$S/hc-spawn.sh" 101 work rw-codex "$T/task.md" >/dev/null 2>"$T/err" || code=$?
check "preflight fails: exit 1" "$code" 1
check_has "preflight fails: says why" "$(cat "$T/err")" "codex is not on the hc server's PATH"
check "preflight fails: no hc run" "$(grep -c '^hc run' "$STUB_LOG" || true)" 0

finish

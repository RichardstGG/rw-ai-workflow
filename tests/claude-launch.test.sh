. "$(dirname "$0")/helpers.sh"

repo=$(mkrepo alice RoadScope); cd "$repo"
launch() { : > "$STUB_LOG"; code=0; "$S/claude-launch.sh" "$@" >/dev/null 2>&1 || code=$?; log=$(cat "$STUB_LOG"); }
flags='--permission-mode auto --disallowedTools Bash(git:*) Bash(gh:*) Bash(orca:*)'

launch sonnet
check "no task file: exit 1" "$code" 1
check "no task file: claude not run" "$log" ""
mkdir -p .tmp/rw; echo do it > .tmp/rw/task.md
launch sonnet
check_has "sonnet: rules first" "$log" "claude ## Worker rules"
check_has "sonnet: flags" "$log" "then do it. --model sonnet $flags"
launch opus
check_has "opus: effort high" "$log" "--model opus --effort high $flags"
for bad in "" haiku "sonnet --dangerously-skip-permissions"; do launch $bad; check "refuses '$bad'" "$code" 64; done

# the rules every worker gets
check_has "rules: writes the report file" "$log$(cat "$S/../templates/worker-rules.md")" ".tmp/rw/report.md"
w=$(cat "$S/../templates/worker-rules.md")
for x in "__S__/verify.sh --sandbox" "COMMIT_MESSAGE:" "Do not run orca" "cannot run verify"; do check_has "rules: $x" "$w" "$x"; done
check_lacks "rules: no sandbox claim about .git" "$w" "read-only in the sandbox"

finish

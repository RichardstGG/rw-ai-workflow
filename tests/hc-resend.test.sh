. "$(dirname "$0")/helpers.sh"
repo=$(mkrepo alice RoadScope); cd "$repo"
state=$HOME/automation/task-state/alice__RoadScope/issue-101.env
d=$HOME/.config/herdr-core/templates; mkdir -p "$d"; printf -- '---\nname: rw-codex\n---\n## Rules\n' > "$d/rw-codex.md"
echo "Implement issue 101" > "$T/task.md"
re() { : > "$STUB_LOG"; code=0; out=$("$S/hc-resend.sh" "$@" 2>&1) || code=$?; log=$(cat "$STUB_LOG"); }

export HC_LS_OUT='{"terminals":[{"address":"t7","state":"live","turn":0}]}'
re 101 rw-codex "$T/task.md"
check "resend: prints the name" "$out" roadscope-101-work
check_has "resend: only this worker" "$log" "--label rw_repo=alice__RoadScope --label rw_issue=101 --label rw_role=work --label rw_agent=rw-codex"
check_has "resend: only while idle, rules first" "$log" "hc send --if idle t7 ## Rules"
check_has "resend: then the task" "$log" "Implement issue 101"
check_lacks "resend: never forced" "$log" "--force"
check_has "resend: state recorded" "$(cat "$state")" "WORKER=rw-codex"

rm "$state"
HC_SEND_RC=10 re 101 rw-codex "$T/task.md"
check "not idle: exit 1" "$code" 1
check "not idle: no state" "$([ -e "$state" ] && echo yes || echo no)" no
for t in '{"address":"t7","state":"live","turn":1}' '{"address":"t7","state":"finished","turn":0}'; do
  HC_LS_OUT="{\"terminals\":[$t]}" re 101 rw-codex "$T/task.md"
  check "$t: exit 1" "$code" 1; check_lacks "$t: nothing sent" "$log" "hc send"
done
re 101 ../x "$T/task.md"; check "bad template: exit 64" "$code" 64
re 101 rw-codex "$T/none"; check "no task file: exit 64" "$code" 64

finish

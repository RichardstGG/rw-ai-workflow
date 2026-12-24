. "$(dirname "$0")/helpers.sh"

repo=$(mkrepo alice RoadScope); cd "$repo"
state=$HOME/automation/task-state/alice__RoadScope/issue-101.env
echo "Implement issue 101" > "$T/task.md"
mkdir -p "$HOME/.gemini/antigravity-cli/cache"; echo '{"onboardingComplete": true}' > "$HOME/.gemini/antigravity-cli/cache/onboarding.json"
export ORCA_ORCHESTRATION_OUT='{"ok":true,"result":{"dispatchId":"ctx_1","state":"ready"}}' ORCA_TERMINAL_OUT='{"ok":true,"result":{"terminal":{"handle":"term_1"}}}'
# answers about what is running come from $SHOW and $LIST; everything else goes to the shared stub
stub=$(command -v orca); mkdir -p "$T/orca"; export stub NONE='{"result":{"truncated":false,"terminals":[]}}' GONE='{"result":{"stage":"settled","liveness":"exited"}}'
cat > "$T/orca/orca" <<'O'
#!/usr/bin/env bash
case "$1 $2" in
  "terminal list") echo "orca $*" >> "$STUB_LOG"; printf '%s\n' "${LIST-$NONE}"; exit "${LIST_RC:-0}" ;;
  "orchestration worker-show") echo "orca $*" >> "$STUB_LOG"; printf '%s\n' "${SHOW-$GONE}"; exit "${SHOW_RC:-0}" ;;
esac
exec "$stub" "$@"
O
chmod +x "$T/orca/orca"; export PATH=$T/orca:$PATH
sp() { : > "$STUB_LOG"; code=0; out=$("$S/orca-spawn.sh" "$@" 2>"$T/err") || code=$?; log=$(cat "$STUB_LOG"); err=$(cat "$T/err"); }

sp 101 issue sonnet "$T/task.md"
check "issue: prints the dispatch id" "$out" ctx_1
check "issue: a supervised Claude in the main checkout" "${log%%$'\n'*}" "orca orchestration worker-start --spec-file $T/task.md --task-title roadscope #101 issue Claude --worktree path:$repo --agent claude --model sonnet --keep-open --json --environment local"
check_has "issue: state records it" "$(cat "$state")" "DISPATCH=ctx_1"

check_lacks "issue as a chat: nothing to rename" "$log" "terminal rename"
SHOW='{"result":{"stage":"settled","liveness":"exited","terminal":"term_7"}}' sp 101 issue sonnet "$T/task.md"
check_has "issue as a terminal: gets its name" "$log" "orca terminal rename --terminal term_7 --title roadscope #101 issue Claude"
check "issue as a terminal: prints only the dispatch id" "$out" ctx_1

SHOW='{"result":{"liveness":"live"}}' sp 101 issue sonnet "$T/task.md"
check "issue still running: exit 1" "$code" 1
before=$(cat "$state")
for a in '{"result":{"stage":"ready","liveness":"unverifiable"}}' '{"result":{"stage":"ready"}}' '{"result":{}}' '{"ok":false}' 'not json' ''; do
  SHOW=$a sp 101 issue sonnet "$T/task.md"
  check "issue state '$a': exit 1" "$code" 1; check_lacks "issue state '$a': no second one" "$log" "worker-start"; check_has "issue state '$a': says why" "$err" "Orca cannot tell"
done
SHOW_RC=1 sp 101 issue sonnet "$T/task.md"; check "issue state unknown to Orca: exit 1" "$code" 1; check_lacks "issue state unknown to Orca: no second one" "$log" "worker-start"
check "issue state unclear: task state unchanged" "$(cat "$state")" "$before"
# a follow-up made a new dispatch: the chain is followed to the open one
mkdir -p "$T/bin"; cat > "$T/bin/orca" <<'O'
#!/usr/bin/env bash
echo "orca $*" >> "$STUB_LOG"
case "$*" in *"--dispatch ctx_1 "*) echo '{"result":{"stage":"settled","liveness":"exited","handedOnTo":"ctx_2"}}' ;; *"--dispatch ctx_2 "*) echo '{"result":{"stage":"settled","liveness":"live"}}' ;; *) echo '{"result":{"dispatchId":"ctx_9"}}' ;; esac
O
chmod +x "$T/bin/orca"; PATH=$T/bin:$PATH sp 101 issue sonnet "$T/task.md"
check "open again after a follow-up: exit 1" "$code" 1
SHOW='{"result":{"liveness":"live"}}' sp 101 issue sonnet "$T/task.md"
check_has "issue still running: says how to message it" "$err" "send --to dispatch:ctx_1"
check_lacks "issue still running: no second one" "$log" "worker-start"

sp 101 issue opus "$T/task.md"
check_has "issue on Opus: effort high" "$log" "--agent claude --model opus --effort high"

rm "$state"; ORCA_ORCHESTRATION_RC=1 sp 101 issue sonnet "$T/task.md"
check "Orca refuses: exit 1" "$code" 1
check "Orca refuses: no state" "$([ -e "$state" ] && echo yes || echo no)" no
ORCA_ORCHESTRATION_OUT='not json' sp 101 issue sonnet "$T/task.md"
check "no dispatch id: exit 1" "$code" 1
sp 101 issue sonnet; check "issue without a task: usage error" "$code" 64
sp 101 work rw-codex "$T/task.md"; check "work without a worktree: usage error" "$code" 64

wt=$T/wt; mkdir -p "$wt"; "$S/task-state.sh" 101 WORKTREE="$wt" >/dev/null
env="exec env RW_HOME=$HOME/automation RW_WORKTREES=$HOME/worktree bash"
sp 101 work rw-codex "$T/task.md"
check "work: prints the terminal handle" "$out" term_1
check_has "work: a named tab in the worktree" "$log" "orca terminal create --worktree path:$wt --title roadscope #101 worker (codex) --command $env $S/codex-launch.sh --keep-open --json"
check "work: task copied for the worker" "$(cat "$wt/.tmp/rw/task.md")" "Implement issue 101"
check_has "work: state records the worker" "$(cat "$state")" "WORKER=rw-codex"
check_has "work: state records the terminal" "$(cat "$state")" "TERM_WORK=term_1"

for p in "work|rw-agy-work|agy-launch.sh work" "work|rw-claude|claude-launch.sh sonnet" "work|rw-claude-opus|claude-launch.sh opus" \
  "review|rw-agy-review|agy-launch.sh review" "review|rw-agy-review-lite|agy-launch.sh review gemini-4-neon-medium"; do
  IFS='|' read -r role prog want <<<"$p"
  sp 101 "$role" "$prog" "$T/task.md"; check_has "$prog runs $want" "$log" "bash $S/$want --keep-open --json"
done
sp 101 verify verify.sh; check_has "verify: verify.sh, logged" "$log" "$S/verify.sh $HOME/automation/logs/alice__RoadScope/issue-101/verify "; check_has "verify: named" "$log" "--title roadscope #101 verify "
sp 101 verify ci-wait.sh; check_has "verify: ci-wait.sh allowed" "$log" "$S/ci-wait.sh "

# the typed line keeps the script's exit code and saves its output
mkdir -p "$HOME/automation/projects/alice__RoadScope"; printf 'echo boom; exit 7\n' > "$HOME/automation/projects/alice__RoadScope/verify.sh"
sp 101 verify verify.sh; line=${log##*--command }; line=${line% --keep-open*}
(cd "$repo" && SHELL=/bin/true bash -c "$line" >/dev/null 2>&1) || true
check "verify line: exit code kept" "$(cat "$HOME/automation/logs/alice__RoadScope/issue-101/verify.exit")" 7
check "verify line: output saved" "$(cat "$HOME/automation/logs/alice__RoadScope/issue-101/verify.log")" boom
sp 101 verify verify.sh
check_has "finished verify: its tab is replaced" "$log" "orca terminal close --terminal term_1"
check "new verify: old exit code gone" "$([ -e "$HOME/automation/logs/alice__RoadScope/issue-101/verify.exit" ] && echo kept || echo gone)" gone
row() { echo '{"result":{"terminals":[{"handle":"'"$1"'","title":"'"$2"'","connected":'"$3"'}]}}'; }
LIST=$(row term_1 x true) sp 101 verify verify.sh
check "running verify: not replaced" "$code" 1; check_lacks "running verify: not closed" "$log" "terminal close"

before=$(cat "$state")
for l in "$(row term_1 x true)" "$(row term_9 'roadscope #101 worker (agy)' true)" "$(row term_1 x null)"; do
  LIST=$l sp 101 work rw-codex "$T/task.md"
  check "worker tab open ($l): exit 1" "$code" 1; check_lacks "worker tab open ($l): no second one" "$log" "terminal create"
done
LIST=$(row term_9 'roadscope #101 worker (agy)' true) sp 101 work rw-codex "$T/task.md"
check_has "stale handle: names the open tab" "$err" "orca terminal close --terminal term_9"
for l in '{"ok":false}' 'not json' '' '{"result":{"truncated":true,"terminals":[]}}'; do
  LIST=$l sp 101 work rw-codex "$T/task.md"
  check "terminal list '$l': exit 1" "$code" 1; check_lacks "terminal list '$l': no second one" "$log" "terminal create"; check_has "terminal list '$l': says why" "$err" "Orca did not say"
done
LIST_RC=1 sp 101 work rw-codex "$T/task.md"; check "terminal list fails: exit 1" "$code" 1; check_lacks "terminal list fails: no second one" "$log" "terminal create"
check "unclear terminals: task state unchanged" "$(cat "$state")" "$before"
for l in "$(row term_1 'roadscope #101 worker (codex)' false)" "$(row term_9 'roadscope #10 worker (agy)' true)" "$(row term_9 'roadscope #101 reviewer (agy)' true)"; do
  LIST=$l sp 101 work rw-codex "$T/task.md"; check "earlier worker gone ($l): starts" "$code" 0
done
before=$(cat "$state")
for r in '{"ok":false}' 'not json' ''; do
  ORCA_TERMINAL_OUT=$r sp 101 work rw-codex "$T/task.md"
  check "terminal answer '$r': exit 1" "$code" 1; check "terminal answer '$r': state unchanged" "$(cat "$state")" "$before"
done
ORCA_TERMINAL_RC=1 sp 101 work rw-codex "$T/task.md"
check "Orca opens no terminal: exit 1" "$code" 1

sp '#101' issue sonnet "$T/task.md"; check "non-numeric issue: usage error" "$code" 64
# only the workflow's own programs: an allowed orca-spawn.sh must not run arbitrary commands
for bad in "work|gh pr merge 5" "work|rw-codex; rm -rf x" "work|rw-agy-review" "work|sonnet" "verify|bash -c x" "verify|/other/verify.sh" "issue|bash" "issue|fable" "issue|rw-claude" "review|codex" "boss|claude"; do
  sp 101 "${bad%%|*}" "${bad#*|}" "$T/task.md"
  check "refuses ${bad%%|*} '${bad#*|}'" "$code" 64; check "refuses ${bad%%|*} '${bad#*|}': Orca not called" "$log" ""
done

mkdir -p "$HOME/.codex"; echo 'model = "m-gone"' > "$HOME/.codex/config.toml"; echo '{"models":[{"slug":"m-ok","visibility":"list"}]}' > "$HOME/.codex/models_cache.json"
sp 101 work rw-codex "$T/task.md"
check "preflight fails: exit 1" "$code" 1
check_has "preflight fails: says why" "$err" "m-gone is not available"
check_lacks "preflight fails: no terminal" "$log" "terminal create"

finish

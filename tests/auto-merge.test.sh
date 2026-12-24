. "$(dirname "$0")/helpers.sh"

# gh double for the calls auto-merge.sh makes (gh applies -q itself, so outputs are post-filter)
mkdir -p "$T/bin"; cat > "$T/bin/gh" <<'GH'
#!/usr/bin/env bash
echo "gh $*" >> "$STUB_LOG"
if [ "$1 $2" = "${FAIL_GH:-}" ]; then exit 1; fi
case "$1 $2" in
  "issue view") printf '%b\n' "${LABELS:-}" ;;
  "pr view") echo "$VIEW" ;;
  "pr merge") ;;
  "issue list") echo "${VERIFY_ISSUE:-}" ;;
  "issue create") echo "https://github.com/alice/RoadScope/issues/99" ;;
  "issue comment") cat > "$STUB_LOG.comment" ;;
esac
GH
chmod +x "$T/bin/gh"; export PATH="$T/bin:$PATH"

repo=$(mkrepo alice RoadScope); cd "$repo"
cfg=$HOME/automation/projects/alice__RoadScope; mkdir -p "$cfg"
wt=$T/wt/issue-7; git worktree add -q -b ai/issue-7 "$wt"
pr=https://github.com/alice/RoadScope/pull/9
(cd "$wt" && echo x > app.txt && git add app.txt && git commit -qm app && "$S/task-state.sh" 7 PR=$pr >/dev/null)
head=$(git -C "$wt" rev-parse HEAD)
log=$HOME/automation/logs/alice__RoadScope/issue-7; mkdir -p "$log"
printf 'ok\nVERDICT: APPROVE\n' > "$log/review.md"
echo 'RW_AUTO_MERGE=true' > "$cfg/config.sh"
good="$head false MERGEABLE 0 0"
st=$HOME/automation/task-state/alice__RoadScope
# what agy-launch.sh review and verify.sh record for the worktree's HEAD
gates() { git -C "$wt" rev-parse HEAD > "$st/issue-7.reviewed"; git -C "$wt" rev-parse 'HEAD^{tree}' > "$st/issue-7.verified"; }
gates
am() { : > "$STUB_LOG"; rm -f "$STUB_LOG.comment"; code=0; out=$(cd "$wt" && "$S/auto-merge.sh" "$@" 2>&1) || code=$?; merged=$(grep -c '^gh pr merge' "$STUB_LOG" || true); }

# one failing gate at a time: exit 2, the reason, no merge
blocked() { check "$1: exit 2" "$code" 2; check_has "$1: reason" "$out" "$2"; check "$1: not merged" "$merged" 0; }
echo 'RW_AUTO_MERGE=false' > "$cfg/config.sh"; VIEW=$good am; blocked "auto-merge off" "RW_AUTO_MERGE=false"
echo 'RW_AUTO_MERGE=true' > "$cfg/config.sh"
VIEW=$good LABELS='ai:review\nai:human-review' am; blocked "human-review label" "ai:human-review"
VIEW="$head true MERGEABLE 0 0" am; blocked "draft" "draft"
VIEW="$head false CONFLICTING 0 0" am; blocked "conflict" "conflicts"
VIEW="$head false MERGEABLE 2 0" am; blocked "CI not green" "2 CI check"
VIEW="0000000 false MERGEABLE 0 0" am; blocked "PR head moved" "not this worktree's HEAD"
printf 'VERDICT: APPROVE\nfixed\nVERDICT: CHANGES\n' > "$log/review.md"; VIEW=$good am; blocked "last verdict CHANGES" "agy has not approved"
rm "$log/review.md"; VIEW=$good am; blocked "no review" "agy has not approved"
printf 'VERDICT: APPROVE\n' > "$log/review.md"
echo dirty > "$wt/app.txt"; VIEW=$good am; blocked "dirty worktree" "uncommitted"
git -C "$wt" checkout -q app.txt

# the review and the host verify must be for this very commit
rm "$st/issue-7.reviewed"; VIEW=$good am; blocked "reviewed commit not recorded" "agy reviewed no recorded commit"
gates; git -C "$wt" commit -q --allow-empty -m newer
VIEW="$(git -C "$wt" rev-parse HEAD) false MERGEABLE 0 0" am; blocked "old APPROVE, newer commit" "agy reviewed $head"
echo more > "$wt/more.txt"; git -C "$wt" add more.txt; git -C "$wt" commit -q -m more; git -C "$wt" rev-parse HEAD > "$st/issue-7.reviewed"
VIEW="$(git -C "$wt" rev-parse HEAD) false MERGEABLE 0 0" am; blocked "host verify was for an older commit" "host verify has not passed"
git -C "$wt" reset -q --hard "$head"; gates
rm "$st/issue-7.verified"; VIEW=$good am; blocked "host verify not recorded" "host verify has not passed"
printf 'RW_AUTO_MERGE=true\nRW_VERIFY=ci\n' > "$cfg/config.sh"
VIEW=$good am; blocked "ci mode without checks" "no CI check passed"
VIEW="$head false MERGEABLE 0 1" am; check "ci mode, a check passed: merged without host verify" "$code $merged" "0 1"
printf 'RW_AUTO_MERGE=true\nRW_VERIFY=nope\n' > "$cfg/config.sh"
VIEW=$good am; blocked "unknown RW_VERIFY" "RW_VERIFY"
echo 'RW_AUTO_MERGE=true' > "$cfg/config.sh"; gates

(cd "$wt" && mkdir -p contracts/v1 && echo y > contracts/v1/a.yaml && git add contracts && git commit -qm c)
printf 'RW_AUTO_MERGE=true\nRW_HUMAN_REVIEW=("contracts/*")\n' > "$cfg/config.sh"
VIEW="$(git -C "$wt" rev-parse HEAD) false MERGEABLE 0 0" am; blocked "human-review path (* crosses /)" "contracts/v1/a.yaml"
(cd "$wt" && echo z > CLAUDE.md && git add CLAUDE.md && git commit -qm d)
echo 'RW_AUTO_MERGE=true' > "$cfg/config.sh"
VIEW="$(git -C "$wt" rev-parse HEAD) false MERGEABLE 0 0" am; blocked "default list has CLAUDE.md" "CLAUDE.md"
git -C "$wt" reset -q --hard "$head"

# RW_HUMAN_REVIEW sees both ends of a rename, and names git would quote
printf 'RW_AUTO_MERGE=true\nRW_HUMAN_REVIEW=("docs/decisions/*" "CLAUDE.md")\n' > "$cfg/config.sh"
(cd "$repo" && seq 20 > CLAUDE.md && git add CLAUDE.md && git commit -qm base && git push -q origin main)
git -C "$wt" reset -q --hard main; git -C "$wt" mv CLAUDE.md notes.md; git -C "$wt" commit -qm mv; gates
VIEW="$(git -C "$wt" rev-parse HEAD) false MERGEABLE 0 0" am; blocked "protected file renamed away" "CLAUDE.md"
for name in '決策 一.md' 'two words.md' $'tab\tquote"back\\.md' $'new\nline.md' $'latin\xe9.md'; do
  git -C "$wt" reset -q --hard main; mkdir -p "$wt/docs/decisions"; echo x > "$wt/docs/decisions/$name"
  git -C "$wt" add docs; git -C "$wt" commit -qm name; gates
  VIEW="$(git -C "$wt" rev-parse HEAD) false MERGEABLE 0 0" am; blocked "protected name $(printf %q "$name")" "docs/decisions/$name"
done
git -C "$wt" reset -q --hard "$head"; gates
echo 'RW_AUTO_MERGE=true' > "$cfg/config.sh"

# a failing git or gh is never a pass
mkdir -p "$T/gitbin"; cat > "$T/gitbin/git" <<GIT
#!/usr/bin/env bash
if [ "\$1" = "\$FAIL_GIT" ]; then exit 128; fi
exec $(command -v git) "\$@"
GIT
chmod +x "$T/gitbin/git"
for c in fetch diff status rev-parse; do
  PATH="$T/gitbin:$PATH" FAIL_GIT=$c VIEW=$good am
  check "git $c fails: not merged" "$((code != 0)) $merged" "1 0"
done
for c in "issue view" "pr view"; do
  FAIL_GH=$c VIEW=$good am; check "gh $c fails: not merged" "$((code != 0)) $merged" "1 0"
done

VIEW="$head true CONFLICTING 1 0" LABELS=ai:human-review am
check "every failure listed" "$(grep -c '^- ' <<<"$out")" 4

VIEW=$good am
check "all gates hold: exit 0" "$code" 0
check_has "merged with a merge commit" "$(cat "$STUB_LOG")" "gh pr merge $pr --merge --match-head-commit $head"
check_lacks "no verify file: nothing posted" "$(cat "$STUB_LOG")" "issue comment"

: > "$T/verify.md"; VIEW=$good am --verify "$T/verify.md"
check_lacks "empty verify file: nothing posted" "$(cat "$STUB_LOG")" "issue comment"

printf -- '- 實機測藍牙重連\n' > "$T/verify.md"
VIEW=$good VERIFY_ISSUE=42 am --verify "$T/verify.md"
check_has "verify: comment on the existing ai:verify issue" "$(cat "$STUB_LOG")" "gh issue comment 42"
check_lacks "verify: no second tracking issue" "$(cat "$STUB_LOG")" "issue create"
check_has "verify: comment names the issue and PR" "$(cat "$STUB_LOG.comment")" "#7 $pr"
check_has "verify: comment has the items" "$(cat "$STUB_LOG.comment")" "實機測藍牙重連"

VIEW=$good am --verify "$T/verify.md"
check_has "verify: creates the tracking issue when missing" "$(cat "$STUB_LOG")" "gh issue create --repo alice/RoadScope --title 待人工驗證 --label ai:verify"
check_has "verify: then comments on it" "$(cat "$STUB_LOG")" "gh issue comment 99"

(cd "$wt" && "$S/task-state.sh" 7 PR= >/dev/null); VIEW=$good am
check "no PR recorded: usage error" "$code" 64

"$S/task-state.sh" 7 PR=$pr WORKTREE="$wt" >/dev/null; : > "$STUB_LOG"
code=0; (cd "$repo" && VIEW=$good "$S/auto-merge.sh" 7 --verify "$T/verify.md" >/dev/null 2>&1) || code=$?
check "with N, from the main checkout: merged" "$code $(grep -c '^gh pr merge' "$STUB_LOG")" "0 1"
code=0; (cd "$repo" && "$S/auto-merge.sh" 8 >/dev/null 2>&1) || code=$?
check "with N, no worktree: usage error" "$code" 64

finish

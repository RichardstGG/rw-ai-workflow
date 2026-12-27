. "$(dirname "$0")/helpers.sh"
here=$(cd "$(dirname "$0")" && pwd)

repo=$(mkrepo alice RoadScope); cd "$repo"
dst=$HOME/.config/herdr-core/templates
run() { code=0; out=$("$S/setup.sh" 2>&1) || code=$?; }

HC_SERVER_RC=1 run
check "hc server down: exit 1" "$code" 1
check_has "hc server down: says so" "$out" "hc server start"
check "hc server down: no templates" "$(ls "$dst" 2>/dev/null)" ""

run
check "setup: exit 0" "$code" 0
check_has "hc server status checked" "$(cat "$STUB_LOG")" "hc server status"
for n in rw-codex rw-claude rw-claude-opus rw-agy-work rw-agy-review rw-agy-review-lite; do
  check "installed $n" "$( [ -f "$dst/$n.md" ] && echo yes)" yes
done
check_lacks "placeholder replaced" "$(cat "$dst"/*.md)" "__S__"
check_has "scripts path filled in" "$(cat "$dst/rw-agy-review.md")" "command: bash $S/agy-launch.sh review"
check_has "verify path filled in" "$(cat "$dst/rw-codex.md")" "$S/verify.sh --sandbox"
check_has "reports install" "$out" "installed template rw-codex"

run
check "rerun: no backups" "$(ls "$dst" | grep -c bak || true)" 0
check_lacks "rerun: nothing reinstalled" "$out" "installed template"

echo mine >> "$dst/rw-codex.md"; run
check_has "changed template: says backed up" "$out" "backed up"
check "changed template: backed up" "$(grep -c mine "$dst/rw-codex.md.bak.rw-herdr-workflow")" 1
check_lacks "changed template: overwritten" "$(cat "$dst/rw-codex.md")" "mine"

p=.claude/settings.local.json
check "settings valid json" "$(python3 -m json.tool "$p" >/dev/null && echo ok)" ok
deny=$(python3 -c 'import json,sys; print("\n".join(json.load(open(sys.argv[1]))["permissions"]["deny"]))' "$p")
allow=$(python3 -c 'import json,sys; print("\n".join(json.load(open(sys.argv[1]))["permissions"]["allow"]))' "$p")
check_has "deny hc server" "$deny" "Bash(hc server *)"
check_has "deny hc send --force" "$deny" "Bash(hc send --force *)"
check_has "allow hc wait" "$allow" "Bash(hc wait *)"
check_lacks "no raw hc run (bypasses deny)" "$allow" "Bash(hc run"
check_lacks "no raw hc send (bypasses deny)" "$allow" "Bash(hc send"
check "exclude entries" "$(grep -v '^#' .git/info/exclude)" "$(printf '.tmp/\n.codex/\n.claude/settings.local.json')"
check_lacks "config template: no CODEX_MODEL" "$(cat "$HOME/automation/projects/alice__RoadScope/config.sh")" "CODEX_MODEL"

rules() { python3 -c 'import json,sys; print("\n".join(r for r in json.load(open(sys.argv[1]))["permissions"]["allow"] if "/auto-merge.sh" in r))' "$p"; }
check "auto-merge not allowed by default" "$(rules)" ""
"$S/setup.sh" --allow-auto-merge >/dev/null
check "--allow-auto-merge: full path, no leading wildcard" "$(rules)" "Bash($S/auto-merge.sh *)"
sed -i.bak "s#Bash($S/auto-merge.sh#Bash(/x/rw-herdr-workflow/rw-herdr-workflow/0.1.0/scripts/auto-merge.sh#" "$p"
run
check "rerun after an update: consent kept, path moved" "$(rules)" "Bash($S/auto-merge.sh *)"
# files left by the earlier plugin, as its setup wrote them, plus the owner's own rules
for v in 0.5.1 0.6.0; do for by in rw-ai-workflow rw-orca-workflow; do
  python3 - "$here/fixtures/settings-$v.json" "$p" "$by" <<'P'
import json, sys
src, dst, by = sys.argv[1:]
d = json.load(open(src)); d["env"] = {"MINE": "1"}; perm = d["permissions"]
perm["allow"] += ["Bash(my-own *)", f"Bash(/x/{by}/{by}/0.6.0/scripts/auto-merge.sh *)"]; perm["deny"] += ["Bash(my-deny *)"]
json.dump(d, open(dst, "w"))
P
  cp "$p" "$T/before.json"; run
  check "$v settings from $by: one auto-merge rule, this plugin's" "$(rules)" "Bash($S/auto-merge.sh *)"
  check "$v settings from $by: nothing else lost, every template rule there" "$(python3 - "$T/before.json" "$p" "$S/../templates/settings.local.json" <<'P'
import json, sys
b, a = (json.load(open(f)) for f in sys.argv[1:3])
t = json.loads(open(sys.argv[3]).read().replace("__REPO__", "alice/RoadScope").replace("__BASE__", "main"))
for k in ("allow", "deny"):
    have = a["permissions"][k]; want = [r for r in b["permissions"][k] if "/auto-merge.sh" not in r] + t["permissions"][k]
    print(*(f"missing {k} {r}" for r in want if r not in have), *(f"twice {r}" for r in set(have) if have.count(r) > 1), sep="", end="")
if a.get("env") != b["env"]: print("env changed")
P
)" ""
done; done
check_has "gh pr merge still denied" "$(cat "$p")" "Bash(gh pr merge *)"
code=0; "$S/setup.sh" --bogus >/dev/null 2>&1 || code=$?
check "unknown option: exit 64" "$code" 64

finish

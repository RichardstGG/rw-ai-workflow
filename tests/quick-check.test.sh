. "$(dirname "$0")/helpers.sh"

repo=$(mkrepo alice RoadScope); cd "$repo"
cfg=$HOME/automation/projects/alice__RoadScope; mkdir -p "$cfg"
qc() { code=0; out=$("$S/quick-check.sh" 2>&1) || code=$?; }

printf 'echo ok\n' > good.sh; printf 'clean\n' > a.txt; git add good.sh a.txt
qc
check "clean change: exit 0" "$code" 0
check_has "no config: host mode" "$out" "VERIFY=host"

echo 'RW_VERIFY=ci' > "$cfg/config.sh"; qc
check_has "RW_VERIFY=ci: ci mode" "$out" "VERIFY=ci"

printf 'if then\n' > bad.sh; git add bad.sh; qc
check "staged .sh with a syntax error: exit 1" "$code" 1
git rm -q --cached bad.sh; rm bad.sh

printf 'trailing   \n' > b.txt; git add b.txt; qc
check "trailing whitespace: exit 1" "$code" 1
git rm -q --cached b.txt; rm b.txt

git commit -qm x; git rm -q good.sh; qc
check "deleted .sh is not parsed: exit 0" "$code" 0

echo 'RW_VERIFY=both' > "$cfg/config.sh"; qc
check "bad RW_VERIFY: usage error" "$code" 64

finish

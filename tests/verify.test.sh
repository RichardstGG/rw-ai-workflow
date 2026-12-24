. "$(dirname "$0")/helpers.sh"

repo=$(mkrepo alice RoadScope); cd "$repo"
wt=$T/wt/issue-7; git worktree add -q -b ai/issue-7 "$wt"
v=$HOME/automation/projects/alice__RoadScope/verify.sh; mkdir -p "$(dirname "$v")"
rec=$HOME/automation/task-state/alice__RoadScope/issue-7.verified
echo 'echo "ran $*"; [ ! -e "$PWD/bad.txt" ]' > "$v"
run() { code=0; out=$(cd "$wt" && "$S/verify.sh" "$@" 2>&1) || code=$?; got=$(cat "$rec" 2>/dev/null || echo none); }

echo a > "$wt/a.txt"; git -C "$wt" add a.txt
run
check "staged change: exit 0" "$code" 0
git -C "$wt" commit -qm a
check "staged change: record matches the commit made from it" "$got" "$(git -C "$wt" rev-parse 'HEAD^{tree}')"

run --sandbox
check_has "sandbox: passed on" "$out" "ran --sandbox"
echo b > "$wt/b.txt"; git -C "$wt" add b.txt; git -C "$wt" commit -qm b
run --sandbox
check_lacks "sandbox: records nothing" "$got" "$(git -C "$wt" rev-parse 'HEAD^{tree}')"

run; touch "$wt/bad.txt"; git -C "$wt" add bad.txt
run; check "failing verify: exit code kept, old record dropped" "$code $got" "1 none"
git -C "$wt" rm -qf bad.txt

echo c > "$wt/a.txt"; run
check "unstaged change: runs, records nothing" "$code $got" "0 none"
check_has "unstaged change: says so" "$out" "not recorded"
git -C "$wt" checkout -q a.txt; echo u > "$wt/u.txt"; run
check "untracked file: records nothing" "$code $got" "0 none"
rm "$wt/u.txt"

echo 'echo gen > a.txt' > "$v"; run
check "verify changes a file: records nothing" "$code $got" "0 none"
git -C "$wt" checkout -q a.txt

cd "$repo"; "$S/verify.sh" >/dev/null 2>&1
check "outside an issue worktree: records nothing" "$(ls "$(dirname "$rec")" 2>/dev/null | grep -c verified || true)" 0

finish

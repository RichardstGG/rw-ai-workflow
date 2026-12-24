#!/usr/bin/env bash
# usage: verify.sh [--sandbox]   (run inside a worktree) -- runs the project's verify script from its repo root.
# Lookup: $RW_HOME/projects/<owner>__<repo>/verify.sh, else <worktree>/scripts/ai/verify.sh.
# --sandbox: worker mode; the project script must skip socket/D-Bus/network steps and print ENV_LIMITED for them.
# Without arguments, in an issue worktree: a pass records the verified tree in $RW_STATE/issue-N.verified for auto-merge.sh.
# It is the tree a commit of the index gets, so the change may be staged or committed; anything unstaged or untracked: no record.
set -euo pipefail
. "$(dirname "$0")/lib.sh"; rw_load
root=$(git rev-parse --show-toplevel); cd "$root"; n=$(rw_issue); rec=
if [ $# -eq 0 ] && [[ $n =~ ^[0-9]+$ ]]; then rec=$RW_STATE/issue-$n.verified; rm -f "$rec"; fi
v=$(rw_verify "$root")
[ -n "$rec" ] || exec bash "$v" "$@"
tree() { local u; u=$(git ls-files -o --exclude-standard) && [ -z "$u" ] && git diff --quiet --ignore-submodules=none && git write-tree; }
before=$(tree) || before=
bash "$v"
if [ -n "$before" ] && [ "$(tree)" = "$before" ]; then mkdir -p "$RW_STATE"; echo "$before" > "$rec"
else echo "verify passed but was not recorded for auto-merge: the worktree has unstaged or untracked changes" >&2; fi

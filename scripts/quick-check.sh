#!/usr/bin/env bash
# usage: quick-check.sh   (run inside a worktree, after `git add`) -- cheap host checks on the staged change; last line VERIFY=host|ci
# Checks: git diff --cached --check (whitespace errors, conflict markers), bash -n on every staged *.sh.
# VERIFY is RW_VERIFY from the project's config.sh: host -> run the full verify.sh next; ci -> push and wait for the PR's CI (ci-wait.sh).
# exit: 0 ok | 1 a check failed | 64 RW_VERIFY is not host or ci
set -euo pipefail
. "$(dirname "$0")/lib.sh"; rw_load
case "$RW_VERIFY" in host|ci) ;; *) echo "RW_VERIFY must be host or ci, got '$RW_VERIFY' ($RW_PROJECT/config.sh)" >&2; exit 64 ;; esac
cd "$(git rev-parse --show-toplevel)"; rc=0
git diff --cached --check || rc=1
while IFS= read -r -d '' f; do bash -n "$f" || rc=1; done < <(git diff --cached --name-only -z --diff-filter=d -- '*.sh')
if [ $rc = 0 ]; then echo "quick check OK"; else echo "quick check FAILED"; fi
echo "VERIFY=$RW_VERIFY"
exit $rc

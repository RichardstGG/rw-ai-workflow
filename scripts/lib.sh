# Sourced by the other scripts. Everything the workflow keeps lives outside the project's git repo:
#   $RW_HOME/projects/<owner>__<repo>/config.sh   per-project settings (optional; see templates/config.sh)
#   $RW_HOME/projects/<owner>__<repo>/verify.sh   per-project verify (optional; else <repo>/scripts/ai/verify.sh)
#   $RW_HOME/task-state/<owner>__<repo>/issue-N.env   worker, Orca handles, worktree, PR per issue
#   $RW_HOME/logs/<owner>__<repo>/issue-N/            prompts, worker output, agy logs
#   $RW_WORKTREES/<owner>__<repo>/issue-N              one git worktree per issue
RW_HOME=${RW_HOME:-$HOME/automation}
RW_WORKTREES=${RW_WORKTREES:-$HOME/worktree}

# owner/repo from the origin URL (git@host:o/r.git or https://host/o/r)
rw_slug() { git remote get-url origin | sed -E 's#\.git$##; s#^.*[:/]([^/]+/[^/]+)$#\1#'; }

# rw_load: run inside the main checkout or any of its worktrees
rw_load() {
  RW_MAIN=$(cd "$(git rev-parse --path-format=absolute --git-common-dir)/.." && pwd)
  RW_SLUG=$(rw_slug); local k=${RW_SLUG/\//__}
  RW_PROJECT=$RW_HOME/projects/$k; RW_STATE=$RW_HOME/task-state/$k; RW_LOGS=$RW_HOME/logs/$k; RW_WT=$RW_WORKTREES/$k
  RW_BASE=$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null | sed 's|^origin/||' || true)
  RW_BASE=${RW_BASE:-main}
  RW_CODEX_NETWORK=false; RW_WRITABLE_ROOTS=(); RW_READ_ROOTS=(); RW_VERIFY=host
  RW_CODEX_HOOKS=false; RW_AGY_SEARCH=false
  RW_AUTO_MERGE=false; RW_HUMAN_REVIEW=('.github/*' 'AGENTS.md' 'CLAUDE.md')
  if [ -f "$RW_PROJECT/config.sh" ]; then . "$RW_PROJECT/config.sh"; fi
}

# rw_short: the repo name as a prefix for Orca task and tab names (a-z 0-9 -, at most 20 chars); call after rw_load
rw_short() {
  local r; r=$(printf '%s' "${RW_SLUG#*/}" | tr A-Z a-z | sed -E 's/[^a-z0-9]+/-/g; s/^-+//')
  r=${r:0:20}; while [[ $r == *- ]]; do r=${r%-}; done
  echo "${r:-repo}"
}

# rw_verify <worktree>: path of the verify script to use
rw_verify() {
  if [ -f "$RW_PROJECT/verify.sh" ]; then echo "$RW_PROJECT/verify.sh"
  elif [ -f "$1/scripts/ai/verify.sh" ]; then echo "$1/scripts/ai/verify.sh"
  else echo "no verify script: add $RW_PROJECT/verify.sh (see ai-setup)" >&2; return 1; fi
}

# rw_log_dir N: per-issue log dir (created)
rw_log_dir() { mkdir -p "$RW_LOGS/issue-$1" && echo "$RW_LOGS/issue-$1"; }

# rw_issue: N of the issue worktree $PWD is in (its directory is issue-N)
rw_issue() { local n; n=$(basename "$(git rev-parse --show-toplevel)"); echo "${n#issue-}"; }

# rw_work_model: the WORK_MODEL ai-run recorded for the issue whose worktree is $PWD (empty if none); call after rw_load
rw_work_model() {
  local n; n=$(rw_issue)
  ( WORK_MODEL=; if [ -f "$RW_STATE/issue-$n.env" ]; then . "$RW_STATE/issue-$n.env"; fi; echo "${WORK_MODEL:-}" )
}

# rw_work_prompt: a worker's first message: the rules, then where its task is (orca-spawn.sh puts it there); call in the worktree
rw_work_prompt() {
  local s; s=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
  [ -s .tmp/rw/task.md ] || { echo "no task in $PWD/.tmp/rw/task.md" >&2; return 1; }
  sed "s|__S__|$s|g" "$s/../templates/worker-rules.md"
  printf '\n## Task\nYour task is in .tmp/rw/task.md. Read the whole file first, then do it.\n'
}

# rw_orca ARGS...: the Orca CLI, pinned to this machine (the worktrees and logs are here)
rw_orca() { "${ORCA_CLI_COMMAND:-orca}" "$@" --environment local; }

# rw_dispatch ID: "<id> <stage> <liveness>" of the issue Claude first started as dispatch ID. Each follow-up message to a finished
# one makes a new dispatch, so follow the chain to the current one. Fails when Orca does not know it.
rw_dispatch() {
  local id=$1 out next stage live
  while :; do
    out=$(rw_orca orchestration worker-show --dispatch "$id" --json) || return 1
    read -r next stage live < <(python3 -c '
import json, sys
r = json.load(sys.stdin)["result"]
print(*(r.get(k) or "-" for k in ("handedOnTo", "stage", "liveness")))' <<<"$out") || return 1
    [ "$next" != - ] || { echo "$id $stage $live"; return; }
    id=$next
  done
}

# rw_timeout SECS CMD...: run CMD, end it after SECS (exit 124). python3 because macOS has no `timeout`.
rw_timeout() {
  python3 -c 'import subprocess, sys
try: sys.exit(subprocess.run(sys.argv[2:], timeout=float(sys.argv[1])).returncode)
except subprocess.TimeoutExpired: sys.exit(124)' "$@"
}

# rw_agy_trust add|rm DIR: add DIR to (or drop it from) agy's trustedWorkspaces, keeping every other setting.
# agy's trust does not cover subfolders, so each issue worktree needs its own entry, or agy stops at a trust prompt.
rw_agy_trust() {
  python3 - "$1" "$2" "$HOME/.gemini/antigravity-cli/settings.json" <<'PY'
import json, os, sys
op, d, f = sys.argv[1:]
try:
    s = json.load(open(f))
except FileNotFoundError:
    if op == "rm": sys.exit(0)
    s = {}
t = [x for x in s.get("trustedWorkspaces", []) if x != d]
if op == "add": t.append(d)
s["trustedWorkspaces"] = t
os.makedirs(os.path.dirname(f), exist_ok=True)
with open(f + ".tmp", "w") as o: json.dump(s, o, indent=2)
os.replace(f + ".tmp", f)
PY
}

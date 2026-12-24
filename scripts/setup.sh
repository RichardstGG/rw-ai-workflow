#!/usr/bin/env bash
# usage: setup.sh [--allow-auto-merge]   (run inside the project's main checkout) -- idempotent; writes nothing that git tracks:
#   $RW_HOME/{logs,task-state,projects}/<owner>__<repo>, $RW_WORKTREES, a config.sh template,
#   .git/info/exclude entries, Claude permissions in .claude/settings.local.json, Codex trust for the repo,
#   and the project in Orca, with worktrees made outside Orca shown (rerun after a plugin update, for new permission rules).
# --allow-auto-merge (only with the user's OK): also allows this version's auto-merge.sh by its full path. Claude Code's auto
#   mode drops allow rules that start with a wildcard, so without it the classifier judges, and sometimes blocks, each merge.
#   A later run without the flag moves that rule to the current path; `gh pr merge` itself stays denied.
# exit: 0 ok | 1 Orca not running, or it did not take the project | 64 usage
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); T=$here/../templates
. "$here/lib.sh"; rw_load
am=${1:-}; [ $# -eq 0 ] || [ "$*" = --allow-auto-merge ] || { echo "usage: setup.sh [--allow-auto-merge]" >&2; exit 64; }
rw_orca status --json 2>/dev/null | grep -Eq '"reachable": *true' || { echo "Orca is not running (or its CLI is not on PATH); open Orca, or start it with: orca open" >&2; exit 1; }
cd "$RW_MAIN"
mkdir -p "$RW_PROJECT" "$RW_STATE" "$RW_LOGS" "$RW_WORKTREES"
if [ ! -f "$RW_PROJECT/config.sh" ]; then
  sed "s|__BASE__|$RW_BASE|" "$T/config.sh" > "$RW_PROJECT/config.sh"; echo "created $RW_PROJECT/config.sh"
fi

excl=$(git rev-parse --git-path info/exclude); mkdir -p "$(dirname "$excl")"
for p in .tmp/ .codex/ .claude/settings.local.json; do
  grep -qxF "$p" "$excl" 2>/dev/null || { echo "$p" >> "$excl"; echo "excluded $p"; }
done

# Claude permissions: merge (never remove the user's own rules); pushes to $RW_BASE are denied, so rerun after changing it
mkdir -p .claude
python3 - "$T/settings.local.json" "$RW_SLUG" "$RW_BASE" .claude/settings.local.json "$here/auto-merge.sh" "$am" <<'P'
import json, os, re, sys
tpl, slug, base, p, merge, flag = sys.argv[1:]
new = json.loads(open(tpl).read().replace("__REPO__", slug).replace("__BASE__", base))
old = json.load(open(p)) if os.path.exists(p) else {}
perm = old.setdefault("permissions", {})
for k in ("allow", "deny"):
    perm[k] = list(dict.fromkeys(perm.get(k, []) + new["permissions"][k]))
old_rule = re.compile(r"Bash\(/[^*]*/rw-ai-workflow/[^*]*/scripts/auto-merge\.sh \*\)")
kept = [r for r in perm["allow"] if not old_rule.fullmatch(r)]
if flag or len(kept) < len(perm["allow"]):
    perm["allow"] = [r for r in kept if r != f"Bash({merge} *)"] + [f"Bash({merge} *)"]
json.dump(old, open(p, "w"), indent=2, ensure_ascii=False); open(p, "a").write("\n")
P
python3 -m json.tool .claude/settings.local.json >/dev/null

# Codex resolves trust for a git worktree from its main repository, so trusting the main checkout covers $RW_WORKTREES.
cfg=~/.codex/config.toml
if [ -f "$cfg" ] && ! grep -qF "[projects.\"$RW_MAIN\"]" "$cfg"; then
  cp "$cfg" "$cfg.bak.rw-ai-workflow"
  printf '\n[projects."%s"]\ntrust_level = "trusted"\n' "$RW_MAIN" >> "$cfg"
  echo "codex trust added (backup: $cfg.bak.rw-ai-workflow)"
fi
# Orca opens agents only in workspaces it knows: register the project and show the worktrees under $RW_WORKTREES
if ! rw_orca repo show --repo "path:$RW_MAIN" --json >/dev/null 2>&1; then
  rw_orca repo add --path "$RW_MAIN" --json >/dev/null; echo "added $RW_MAIN to Orca"
fi
rw_orca repo set --repo "path:$RW_MAIN" --external-worktree-visibility show --json >/dev/null
echo "setup OK: $RW_SLUG (base $RW_BASE); project dir $RW_PROJECT"

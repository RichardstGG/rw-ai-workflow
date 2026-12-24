#!/usr/bin/env bash
# usage: preflight.sh codex [MODEL] | agy
# Checks what would stop a worker before it starts on its task, and prints every problem at once.
# Changes nothing and never starts codex. orca-spawn.sh runs it; ai-setup too.
#   codex: codex (and node, if codex is a node script) on PATH; MODEL, else the model in ~/.codex/config.toml, is one
#          Codex last listed for this account (~/.codex/models_cache.json; skipped when Codex has not written it yet)
#   agy:   agy on PATH, first-run setup finished, signed in
# exit: 0 ok | 1 problems (listed) | 64 usage
set -euo pipefail
. "$(dirname "$0")/lib.sh"
bad=()
case "${1:-}" in
  codex)
    if ! bin=$(command -v codex); then
      bad+=("codex is not on PATH: install it, or link it into ~/.local/bin")
    elif [ -f "$bin" ] && head -n 1 "$bin" | grep -aq '^#!.*node' && ! command -v node >/dev/null; then
      bad+=("node, which codex needs, is not on PATH: link it into ~/.local/bin")
    fi
    cfg=$HOME/.codex/config.toml; m=${2:-}
    if [ -z "$m" ] && [ -f "$cfg" ]; then m=$(sed -n '/^\[/q; s/^model *= *"\([^"]*\)".*/\1/p' "$cfg"); fi
    cache=$HOME/.codex/models_cache.json
    if [ -n "$m" ] && [ -f "$cache" ]; then
      avail=$(python3 -c '
import json, sys
ms = json.load(open(sys.argv[1]))["models"]
if sys.argv[2] not in [x["slug"] for x in ms]:
    print(", ".join(x["slug"] for x in ms if x.get("visibility") == "list"))' "$cache" "$m") || avail=
      if [ -n "$avail" ]; then bad+=("Codex model $m is not available to this account; choose one of: $avail (list out of date? start codex once)"); fi
    fi ;;
  agy)
    if ! command -v agy >/dev/null; then
      bad+=("agy is not on PATH: install it, or link it into ~/.local/bin")
    elif ! grep -qE '"onboardingComplete": *true' "$HOME/.gemini/antigravity-cli/cache/onboarding.json" 2>/dev/null; then
      bad+=("agy's first-run setup is not finished: run agy once in a terminal, pick a color scheme and sign in")
    elif ! rw_timeout 30 agy models >/dev/null 2>&1 </dev/null; then
      bad+=("agy models failed (not signed in, or offline): run agy once in a terminal")
    fi ;;
  *) echo "usage: preflight.sh codex [MODEL] | agy" >&2; exit 64 ;;
esac
if [ ${#bad[@]} -gt 0 ]; then echo "preflight $1:"; printf -- '- %s\n' "${bad[@]}"; exit 1; fi

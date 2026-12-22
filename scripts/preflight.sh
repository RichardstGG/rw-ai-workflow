#!/usr/bin/env bash
# usage: preflight.sh codex [MODEL] | agy
# Checks, in the hc server's environment (it does not read .bashrc), what would stop a worker before its task arrives,
# and prints every problem at once. Changes nothing and never starts codex. hc-spawn.sh runs it; ai-setup too.
#   codex: codex (and node, if codex is a node script) on PATH; MODEL, else the model in ~/.codex/config.toml, is one
#          Codex last listed for this account (~/.codex/models_cache.json; skipped when Codex has not written it yet)
#   agy:   agy on PATH, first-run setup finished, signed in
# exit: 0 ok | 1 problems (listed) | 64 usage
set -euo pipefail
in_hc() { hc exec --timeout 30 "$@" 2>/dev/null </dev/null; }
bad=()
case "${1:-}" in
  codex)
    if ! bin=$(in_hc sh -c 'command -v codex'); then
      bad+=("codex is not on the hc server's PATH: link it into a directory that is, e.g. ~/.local/bin")
    elif [ -f "$bin" ] && head -n 1 "$bin" | grep -aq '^#!.*node' && ! in_hc sh -c 'command -v node' >/dev/null; then
      bad+=("node, which codex needs, is not on the hc server's PATH: link it into a directory that is, e.g. ~/.local/bin")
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
    if ! in_hc sh -c 'command -v agy' >/dev/null; then
      bad+=("agy is not on the hc server's PATH: link it into a directory that is, e.g. ~/.local/bin")
    elif ! grep -qE '"onboardingComplete": *true' "$HOME/.gemini/antigravity-cli/cache/onboarding.json" 2>/dev/null; then
      bad+=("agy's first-run setup is not finished: run agy once in a terminal, pick a color scheme and sign in")
    elif ! in_hc agy models >/dev/null; then
      bad+=("agy models failed (not signed in, or offline): run agy once in a terminal")
    fi ;;
  *) echo "usage: preflight.sh codex [MODEL] | agy" >&2; exit 64 ;;
esac
if [ ${#bad[@]} -gt 0 ]; then echo "preflight $1:"; printf -- '- %s\n' "${bad[@]}"; exit 1; fi

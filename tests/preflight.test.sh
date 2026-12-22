. "$(dirname "$0")/helpers.sh"
pf() { code=0; out=$("$S/preflight.sh" "$@" 2>&1) || code=$?; }
mkdir -p "$HOME/.codex" "$HOME/.gemini/antigravity-cli/cache"

pf codex; check "codex, no config or model list: ok" "$code" 0
echo '{"models":[{"slug":"m-ok","visibility":"list"},{"slug":"m-hidden","visibility":"hide"}]}' > "$HOME/.codex/models_cache.json"
printf 'model = "m-gone"\n[profiles.x]\nmodel = "m-ok"\n' > "$HOME/.codex/config.toml"
pf codex; check "default model unavailable: exit 1" "$code" 1
check_has "default model unavailable: names it and the choices" "$out" "m-gone is not available to this account; choose one of: m-ok ("
pf codex m-ok; check "MODEL beats the config" "$code" 0
pf codex m-hidden; check "hidden but accessible model: ok" "$code" 0
HC_EXEC_RC=1 pf codex; check "all problems at once" "$(grep -c '^- ' <<<"$out")" 2
printf '#!/usr/bin/env node\n' > "$T/codex"
cat > "$T/hc" <<'HC'
#!/usr/bin/env bash
case "$*" in *"command -v codex"*) echo "$CODEX_BIN" ;; *"command -v node"*) exit 1 ;; esac
HC
chmod +x "$T/hc"
CODEX_BIN=$T/codex PATH=$T:$PATH pf codex m-ok; check_has "node script without node" "$out" "node, which codex needs"
printf '\x7fELF' > "$T/codex"
CODEX_BIN=$T/codex PATH=$T:$PATH pf codex m-ok; check "native codex needs no node" "$code" 0
check_lacks "codex itself never started" "$(cat "$STUB_LOG")" "codex -"

pf agy; check "agy not set up: exit 1" "$code" 1
check_has "agy not set up: says what to do" "$out" "run agy once"
echo '{"onboardingComplete": true}' > "$HOME/.gemini/antigravity-cli/cache/onboarding.json"
pf agy; check "agy ready: ok" "$code" 0
pf bogus; check "unknown agent: exit 64" "$code" 64

finish

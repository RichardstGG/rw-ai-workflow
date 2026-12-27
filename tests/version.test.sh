. "$(dirname "$0")/helpers.sh"

# both READMEs must open with the plugin.json version, so a bump that skips one fails here
want=$(sed -n 's/.*"version": *"\([^"]*\)".*/\1/p' "$S/../.claude-plugin/plugin.json")
for f in README.md README-EN.md; do
  check "$f version matches plugin.json" "$(sed -n '5p' "$S/../$f")" "**Version:** $want"
done

finish

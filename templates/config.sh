# Per-project settings for rw-ai-workflow, sourced by its scripts. Lives outside the repo.
# Use plain assignments (no `declare`/`local`): this file is sourced inside a function.

RW_BASE=__BASE__                 # base branch for worktrees and PRs

# How ai-run checks a worker's change: host = full verify.sh on this machine;
# ci = only quick checks here (quick-check.sh), then push and wait for the PR's CI (ci-wait.sh). Use ci once CI covers verify.sh.
RW_VERIFY=host

# Auto-merge (auto-merge.sh): true merges a PR once CI (RW_VERIFY=ci) or host verify passed, agy approved, and no gate below stopped it.
RW_AUTO_MERGE=false
# Changed files matching these bash globs (* crosses /) always wait for a human review; add architecture docs,
# dependency manifests and lockfiles, signing/release config, migrations.
RW_HUMAN_REVIEW=('.github/*' 'AGENTS.md' 'CLAUDE.md')

# Codex worker sandbox (written to each worktree's .codex/config.toml)
RW_CODEX_NETWORK=false           # true if tests need a local socket or the network (e.g. flutter test)
RW_CODEX_HOOKS=false             # true loads your Codex hooks in the worker (trust them in codex first, or it stops at a prompt)
RW_WRITABLE_ROOTS=()             # extra dirs the worker may write, e.g. ("$HOME/.pub-cache" "$HOME/sdk/flutter")

# Antigravity worker: extra dirs it may read (not write), e.g. package caches to check library APIs
RW_READ_ROOTS=()
# Antigravity worker and reviewer: true lets them search the web without asking (only search_web, nothing else)
RW_AGY_SEARCH=false

# Antigravity's default models: worker (an issue's own model wins) and reviewer
#AGY_WORK_MODEL=gemini-4-neon-high
#AGY_MODEL=gemini-4-neon-high
# Codex's model and effort live in ~/.codex/config.toml

#!/usr/bin/env bash
# Claude Code SessionStart hook (registered in .claude/settings.json).
# Claude Code doesn't read .github/hooks/*.json, so the Copilot preToolUse hook
# never fires there. Instead, Claude runs $CLAUDE_ENV_FILE before every Bash
# command, so this builds (or refreshes) the devenv cache via
# devenv-agent-env.sh and adds a line sourcing the cache file to it. The cache
# is plain `export` lines, so it works whether Claude's shell is bash or zsh.
# Devenv input changes are picked up at the next session start.
# No-op outside Claude Code (e.g. Copilot also reads .claude/settings.json).
set -u

[ -n "${CLAUDE_ENV_FILE:-}" ] || exit 0

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$script_dir/../../.." && pwd)"
cache="$root/.devenv/agent-env.sh"

# The loader finds devenv itself (even off PATH) and leaves no cache when
# devenv isn't installed, in which case this is a no-op.
env -u DEVENV_ROOT bash -c '. "$1"' _ "$script_dir/devenv-agent-env.sh" >/dev/null 2>&1
[ -f "$cache" ] || exit 0

line="[ -n \"\${DEVENV_ROOT:-}\" ] || . '$cache'"
grep -qxF "$line" "$CLAUDE_ENV_FILE" 2>/dev/null || printf '%s\n' "$line" >> "$CLAUDE_ENV_FILE"

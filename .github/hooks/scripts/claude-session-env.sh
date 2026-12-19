#!/usr/bin/env bash
# Claude Code SessionStart hook (registered in .claude/settings.json).
# Claude Code doesn't read .github/hooks/*.json, so the Copilot preToolUse hook
# never fires there. Instead, Claude runs $CLAUDE_ENV_FILE before every Bash
# command, so this builds (or refreshes) the devenv cache via
# devenv-agent-env.sh and adds a line sourcing the loader to it. The loader
# and its cache work whether Claude's shell is bash or zsh.
# Devenv input changes are picked up at the next session start.
# No-op outside Claude Code (e.g. Copilot also reads .claude/settings.json).
set -u

[ -n "${CLAUDE_ENV_FILE:-}" ] || exit 0

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$script_dir/../../.." && pwd)"
loader="$script_dir/devenv-agent-env.sh"

# Build the cache now so the first Bash command doesn't pay for it. The loader
# finds devenv itself (even off PATH) and leaves no cache when devenv isn't
# installed, in which case this is a no-op.
env -u DEVENV_ROOT bash -c '. "$1"' _ "$loader" >/dev/null 2>&1
[ -f "$root/.devenv/agent-env.sh" ] || exit 0

line=". '$loader'"
grep -qxF "$line" "$CLAUDE_ENV_FILE" 2>/dev/null || printf '%s\n' "$line" >> "$CLAUDE_ENV_FILE"

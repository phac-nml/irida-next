#!/usr/bin/env bash
# Copilot sessionStart hook (registered in .github/hooks/enforce-devenv-shell.json).
# Counterpart to claude-session-env.sh. Copilot hooks can't export variables
# into later shells (the preToolUse hook injects the loader into each command
# instead), so this only builds (or refreshes) the devenv cache via
# devenv-agent-env.sh so the first bash tool call doesn't pay for
# `devenv shell`. The loader finds devenv itself (even off PATH) and is a no-op
# when devenv isn't installed (e.g. the cloud agent sandbox).
set -u

cat >/dev/null

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

env -u DEVENV_ROOT bash -c '. "$1"' _ "$script_dir/devenv-agent-env.sh" >/dev/null 2>&1
exit 0

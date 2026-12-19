#!/usr/bin/env bash
# preToolUse hook: run every agent `bash` tool call inside this repo's devenv
# environment, per AGENTS.md's "Environment (devenv.sh)" section.
#
# Agent shells are fresh, non-interactive processes that never run direnv, so
# without this they'd use the system git/gh/Ruby/Node instead of the versions
# pinned in devenv.nix. Rather than denying such commands, the hook rewrites
# them (via `modifiedArgs`) to first source devenv-agent-env.sh, which loads a
# cached copy of the devenv environment (built once, ~5s; ~10ms afterwards).
#
# Under Copilot no `permissionDecision` is returned, so normal tool approval
# still applies. Codex (.codex/hooks.json) can only rewrite a command by also
# auto-approving it, so there the hook denies commands that don't start with
# the loader line and tells the agent to add it.
# Fails open (leaves the tool call unchanged) on any parsing problem, missing
# interpreter, or when devenv isn't installed (e.g. the cloud agent sandbox).
set -u

input="$(cat)"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Agent harnesses (notably Codex) often run hooks with a minimal PATH, so also
# look in the standard Nix profiles devenv-agent-env.sh searches.
has_devenv=
for candidate in "$(command -v devenv 2>/dev/null)" "$HOME/.nix-profile/bin/devenv" /nix/var/nix/profiles/default/bin/devenv "/etc/profiles/per-user/${USER:-}/bin/devenv" /run/current-system/sw/bin/devenv; do
  if [ -n "$candidate" ] && [ -x "$candidate" ]; then
    has_devenv=1
    break
  fi
done

if ! command -v python3 >/dev/null 2>&1 || [ -z "$has_devenv" ]; then
  printf '{}'
  exit 0
fi

python3 - "$input" "$script_dir/devenv-agent-env.sh" <<'PYEOF'
import json
import shlex
import sys

try:
    event = json.loads(sys.argv[1])
except Exception:
    print("{}")
    sys.exit(0)

loader = sys.argv[2]

tool_name = event.get("toolName") or event.get("tool_name") or ""
if tool_name.lower() != "bash":
    print("{}")
    sys.exit(0)

# Copilot sends camelCase keys and accepts `modifiedArgs`; Codex sends
# `hook_event_name`/`tool_input` (see the Codex branch at the end).
codex = "hook_event_name" in event

tool_args = event.get("toolArgs")
if tool_args is None:
    tool_args = event.get("tool_input")

# toolArgs sometimes arrives as a JSON-encoded string rather than an object,
# depending on the harness.
if isinstance(tool_args, str):
    try:
        tool_args = json.loads(tool_args)
    except Exception:
        tool_args = None

if not isinstance(tool_args, dict):
    print("{}")
    sys.exit(0)

command = tool_args.get("command")
if not isinstance(command, str) or not command.strip():
    print("{}")
    sys.exit(0)

# Skip if the agent copied the injected line from an earlier call. Commands
# that also run `devenv shell` are still rewritten: the loader is a no-op once
# DEVENV_ROOT is set, and matching on that substring misfired on commands that
# merely mention it (e.g. in a heredoc or commit message).
first_line = command.lstrip().split("\n", 1)[0]
if first_line.startswith(". ") and first_line.rstrip().rstrip("'\"").endswith("devenv-agent-env.sh"):
    print("{}")
    sys.exit(0)

# A newline (not `&&`) keeps the original command's semantics intact,
# including heredocs, `set -e`, and its exit status.
modified = dict(tool_args)
modified["command"] = ". " + shlex.quote(loader) + "\n" + command
if codex:
    # Rewriting would require auto-approving the command, so ask the agent to
    # add the loader line itself instead; normal approval still applies.
    print(json.dumps({"hookSpecificOutput": {
        "hookEventName": "PreToolUse",
        "permissionDecision": "deny",
        "permissionDecisionReason": (
            "Run this again with this exact line first, so the command uses "
            "the repo's devenv toolchain (it loads a cached environment and "
            "takes about 10ms):\n. " + shlex.quote(loader)
        ),
    }}))
else:
    print(json.dumps({"modifiedArgs": modified}))
PYEOF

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
# No `permissionDecision` is returned, so normal tool approval still applies.
# Fails open (leaves the tool call unchanged) on any parsing problem, missing
# interpreter, or when devenv isn't installed (e.g. the cloud agent sandbox).
#
# The loader line is relative (`. .github/hooks/scripts/devenv-agent-env.sh`)
# when the event's `cwd` is the repo root, since agents copy it from history
# and it costs tokens on every call; otherwise (cwd missing or elsewhere) it
# falls back to the quoted absolute path.
set -u

input="$(cat)"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Agent harnesses can run hooks with a minimal PATH, so also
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
import os
import shlex
import sys

try:
    event = json.loads(sys.argv[1])
except Exception:
    print("{}")
    sys.exit(0)

loader = sys.argv[2]
repo_root = os.path.realpath(os.path.join(os.path.dirname(loader), "..", "..", ".."))

if event.get("toolName") != "bash":
    print("{}")
    sys.exit(0)

tool_args = event.get("toolArgs")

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

absolute_line = ". " + shlex.quote(loader)
relative_line = ". .github/hooks/scripts/devenv-agent-env.sh"

cwd = event.get("cwd")
at_root = isinstance(cwd, str) and bool(cwd) and os.path.realpath(cwd) == repo_root
loader_line = relative_line if at_root else absolute_line

# Skip if the agent copied an injected line from an earlier call: the
# absolute form anywhere, the relative form only when cwd is the repo root
# (elsewhere it would fail or source another checkout's loader, matching
# restrict-reviewer-execute.sh). Only an exact first line counts; a
# lookalike (e.g. `. /dev/null; …;
# . '…/devenv-agent-env.sh'`) is still rewritten. Commands that also run
# `devenv shell` are still rewritten: the loader is a no-op once DEVENV_ROOT
# is set, and matching on that substring misfired on commands that merely
# mention it (e.g. in a heredoc or commit message).
first_line = command.split("\n", 1)[0]
if first_line == absolute_line or (at_root and first_line == relative_line):
    print("{}")
    sys.exit(0)

# A newline (not `&&`) keeps the original command's semantics intact,
# including heredocs, `set -e`, and its exit status. A copied relative line
# outside the root is replaced rather than kept, so the result has exactly
# one loader line (which restrict-reviewer-execute.sh strips).
if command.startswith(relative_line + "\n"):
    command = command[len(relative_line) + 1:]
modified = dict(tool_args)
modified["command"] = loader_line + "\n" + command
print(json.dumps({"modifiedArgs": modified}))
PYEOF

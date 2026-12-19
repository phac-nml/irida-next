#!/usr/bin/env bash
# Agent-scoped preToolUse hook for irida-next-reviewer and
# irida-next-security-reviewer (see their `hooks` frontmatter). These agents
# are read-only, but `execute` otherwise grants unrestricted shell access.
# This allowlists only non-mutating inspection commands and denies the rest.
# Runs alongside, not instead of, enforce-devenv-shell.sh.
set -u

input="$(cat)"
command -v python3 >/dev/null 2>&1 || { printf '{}'; exit 0; }

python3 - "$input" <<'PYEOF'
import json, re, sys

try:
    event = json.loads(sys.argv[1])
except Exception:
    print("{}"); sys.exit(0)

if (event.get("toolName") or event.get("tool_name")) != "bash":
    print("{}"); sys.exit(0)

args = event.get("toolArgs", event.get("tool_input"))
if isinstance(args, str):
    try:
        args = json.loads(args)
    except Exception:
        args = {"command": args}
command = (args or {}).get("command") if isinstance(args, dict) else None
if not command:
    print("{}"); sys.exit(0)

# enforce-devenv-shell.sh may already have prepended a line sourcing
# devenv-agent-env.sh; check only the agent's original command.
command = re.sub(r"\A\. [^\n]*/\.github/hooks/scripts/devenv-agent-env\.sh'?(\s+#[^\n]*)?\n", "", command)

import os

ALLOWED = re.compile(
    r"^git\s+(log|show|diff|status|blame|ls-files|branch|rev-parse)\b"
    r"|^bundle\s+show\b"
    r"|^pnpm\s+list\b.*--parseable"
    r"|^gh\s+pr\s+view\b"
    r"|^gh\s+issue\s+view\b"
)
# Opt-in, non-mutating security scanners (bin/brakeman, bin/bundler-audit,
# pnpm audit), enabled only for the security-reviewer agent's hook entry via
# the ALLOW_SECURITY_AUDIT env var. Flags that write files or force a DB
# refresh are rejected even when the base command matches, per AGENTS.md's
# guidance not to pass `--update` to bin/bundler-audit manually.
SECURITY_ALLOWED = re.compile(r"^bin/brakeman\b|^bin/bundler-audit\b|^pnpm\s+audit\b")
REJECTED_FLAGS = re.compile(r"(^|\s)(-o\b|--output\b|--update\b|-u\b)")
STRIP = re.compile(r"^([A-Za-z_]\w*=\S*\s+)*(devenv\s+shell\s+--\s*)?([A-Za-z_]\w*=\S*\s+)*")

for segment in re.split(r"&&|\|\||;|\|", command):
    segment = STRIP.sub("", segment.strip())
    allowed = ALLOWED.match(segment)
    if not allowed and os.environ.get("ALLOW_SECURITY_AUDIT") == "1":
        allowed = SECURITY_ALLOWED.match(segment) and not REJECTED_FLAGS.search(segment)
    if not allowed:
        allowed_list = (
            "git log/show/diff/status/blame/ls-files/branch/rev-parse, `bundle "
            "show`, `pnpm list --parseable`, `gh pr view`, or `gh issue view`"
        )
        if os.environ.get("ALLOW_SECURITY_AUDIT") == "1":
            allowed_list += (
                ", or `bin/brakeman`/`bin/bundler-audit`/`pnpm audit` (without "
                "-o/--output/--update/-u flags)"
            )
        print(json.dumps({
            "permissionDecision": "deny",
            "permissionDecisionReason": (
                "Read-only reviewer agents may only run `execute` for "
                + allowed_list + ". Use the read/search/github-mcp-server "
                "tools instead of: " + segment
            ),
        }))
        sys.exit(0)

print(json.dumps({"permissionDecision": "allow"}))
PYEOF

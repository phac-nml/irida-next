#!/usr/bin/env bash
# Agent-scoped preToolUse hook for irida-next-reviewer and
# irida-next-security-reviewer (see their `hooks` frontmatter). These agents
# are read-only, but `execute` otherwise grants unrestricted shell access, and
# no supported harness can restrict it per command declaratively. This
# allowlists a single, simple, non-mutating inspection command and denies
# everything else. Runs alongside, not instead of, enforce-devenv-shell.sh.
set -u

input="$(cat)"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
command -v python3 >/dev/null 2>&1 || { printf '{}'; exit 0; }

python3 - "$input" "$script_dir/devenv-agent-env.sh" <<'PYEOF'
import json, os, re, shlex, sys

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

security_audit = os.environ.get("ALLOW_SECURITY_AUDIT") == "1"


def deny(detail):
    allowed_list = (
        "a single git log/show/diff/status/blame/ls-files/rev-parse, `git "
        "branch` listing, `bundle show`, `pnpm list --parseable`, `gh pr "
        "view`, or `gh issue view` command"
    )
    if security_audit:
        allowed_list += (
            ", or `bin/brakeman`/`bin/bundler-audit check`/`pnpm audit` "
            "(without output/update/fix flags)"
        )
    print(json.dumps({
        "permissionDecision": "deny",
        "permissionDecisionReason": (
            "Read-only reviewer agents may only run `execute` for "
            + allowed_list + ", with no chaining, substitution, redirection, "
            "or `$` expansion. Use the read/search/github-mcp-server tools "
            "instead. Denied: " + detail
        ),
    }))
    sys.exit(0)


# enforce-devenv-shell.sh may already have prepended exactly this line;
# check only the agent's original command.
loader_line = ". " + shlex.quote(sys.argv[2]) + "\n"
if command.startswith(loader_line):
    command = command[len(loader_line):]

# One simple command only: anything that could chain another command,
# substitute one, redirect to a file, or expand into extra arguments
# (`$`-expansion, brace expansion) is rejected before tokenizing.
if re.search(r"[\n\r;&|`$<>]", command) or re.search(r"\{[^{}]*(,|\.\.)[^{}]*\}", command):
    deny(command)

try:
    tokens = shlex.split(command)
except ValueError:
    deny(command)

if tokens[:1] == ["AI_AGENT=1"]:
    tokens = tokens[1:]
if tokens[:3] == ["devenv", "shell", "--"]:
    tokens = tokens[3:]


def abbreviates(token, names):
    # Git, Ruby's OptionParser, and others accept unambiguous long-option
    # prefixes, so `--outp=x` must be treated like `--output=x`.
    if not token.startswith("--"):
        return False
    name = token[2:].split("=", 1)[0]
    return bool(name) and any(n.startswith(name) for n in names)


def short_flags(token):
    return set(token[1:]) if token.startswith("-") and not token.startswith("--") else set()


GIT_READ = {"log", "show", "diff", "status", "blame", "ls-files", "rev-parse"}
BRANCH_OPTIONS = {
    "-a", "-r", "-v", "-vv", "-l", "-i", "--all", "--remotes", "--verbose",
    "--list", "--show-current", "--ignore-case", "--contains", "--no-contains",
    "--merged", "--no-merged", "--points-at", "--sort", "--format", "--color",
    "--no-color", "--column", "--no-column", "--abbrev", "--no-abbrev",
    "--omit-empty",
}
# Options that make `git branch` list (treating names as patterns or option
# values) instead of creating a branch.
BRANCH_LIST_MODE = {
    "-v", "-vv", "-l", "--verbose", "--list", "--contains", "--no-contains",
    "--merged", "--no-merged", "--points-at",
}


def read_only_git_branch(rest):
    options = [t for t in rest if t.startswith("-")]
    for option in options:
        if option.split("=", 1)[0] not in BRANCH_OPTIONS and not re.fullmatch(r"-[arvli]+", option):
            return False
    list_mode = any(
        o.split("=", 1)[0] in BRANCH_LIST_MODE or short_flags(o) & {"v", "l"}
        for o in options
    )
    return list_mode or len(options) == len(rest)


def allowed(tokens):
    if tokens[:1] == ["git"] and len(tokens) > 1:
        if tokens[1] in GIT_READ:
            return not any(abbreviates(t, {"output"}) for t in tokens[2:])
        if tokens[1] == "branch":
            return read_only_git_branch(tokens[2:])
        return False
    if tokens[:2] == ["bundle", "show"]:
        return True
    if tokens[:2] == ["pnpm", "list"]:
        return "--parseable" in tokens
    if tokens[:3] in (["gh", "pr", "view"], ["gh", "issue", "view"]):
        return True
    if not security_audit:
        return False
    if tokens[:1] == ["bin/brakeman"]:
        rest = tokens[1:]
        return not any(
            abbreviates(t, {"output", "interactive-ignore"}) or short_flags(t) & {"o", "I"}
            for t in rest
        )
    if tokens[:1] == ["bin/bundler-audit"]:
        rest = tokens[2:] if tokens[1:2] == ["check"] else tokens[1:]
        return not any(
            not t.startswith("-") or abbreviates(t, {"output", "update"}) or short_flags(t) & {"o", "u"}
            for t in rest
        )
    if tokens[:2] == ["pnpm", "audit"]:
        return not any(abbreviates(t, {"fix", "ignore", "ignore-unfixable"}) for t in tokens[2:])
    return False


if not allowed(tokens):
    deny(command)

print(json.dumps({"permissionDecision": "allow"}))
PYEOF

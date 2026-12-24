#!/usr/bin/env bash
# Agent-scoped preToolUse hook for irida-next-reviewer and
# irida-next-security-reviewer (see their `hooks` frontmatter). These agents
# are read-only, but `execute` otherwise grants unrestricted shell access, and
# no supported harness can restrict it per command declaratively. This
# allowlists a single, simple, non-mutating inspection command (plus a
# branch-only `git fetch` from origin, which updates only remote-tracking
# refs) and denies everything else. Runs alongside, not instead of,
# enforce-devenv-shell.sh.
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
    if len(detail) > 80:
        detail = detail[:77] + "..."
    allowed_list = (
        "git log|show|diff|status|blame|ls-files|rev-parse|range-diff|"
        "merge-base|cherry, git fetch [--no-tags] origin [<branch>|pull/<n>/head...], listing-only "
        "git branch, bundle show, pnpm list --parseable, gh pr|issue view"
    )
    if security_audit:
        allowed_list += (
            ", bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error, "
            "bin/bundler-audit check, pnpm audit [--prod|--dev] "
            "[--audit-level <level>] [--json]"
        )
    print(json.dumps({
        "permissionDecision": "deny",
        "permissionDecisionReason": (
            "Denied `" + detail + "`. Run ONE allowlisted command per call ("
            + allowed_list + "): no ; & | newlines, $, backticks, {a,b}, "
            "redirects, env-var prefixes, # comments, or unquoted globs "
            "(quote '*.rb'). Use read/search/github-mcp-server tools for the rest."
        ),
    }))
    sys.exit(0)


# enforce-devenv-shell.sh may already have prepended exactly one of these
# lines; check only the agent's original command. The relative form is only
# trusted when cwd is the repo root, since elsewhere it would source another
# directory's file.
repo_root = os.path.realpath(os.path.join(os.path.dirname(sys.argv[2]), "..", "..", ".."))
cwd = event.get("cwd")
loader_lines = [". " + shlex.quote(sys.argv[2]) + "\n"]
if isinstance(cwd, str) and cwd and os.path.realpath(cwd) == repo_root:
    loader_lines.append(". .github/hooks/scripts/devenv-agent-env.sh\n")
for loader_line in loader_lines:
    if command.startswith(loader_line):
        command = command[len(loader_line):]
        break

def unquoted(text):
    # The characters bash would see outside quotes and backslash escapes.
    out, quote, escaped = [], None, False
    for ch in text:
        if escaped:
            escaped = False
        elif ch == "\\" and quote != "'":
            escaped = True
        elif quote:
            quote = None if ch == quote else quote
        elif ch in "'\"":
            quote = ch
        else:
            out.append(ch)
    return "".join(out)


# One simple command only: anything that could chain another command,
# substitute one, redirect to a file, or expand into extra arguments is
# rejected before tokenizing. That covers `$`-expansion, brace expansion
# (including nested `{--output=x,@{0}}`), and unquoted globs/parentheses,
# since a glob can expand to a committed file named like `--output=x`. NUL is
# rejected because bash would stop reading the command there.
if (
    re.search(r"[\n\r\0;&|`$<>]", command)
    or re.search(r"\{[^}]*(,|\.\.)", command)
    or re.search(r"[*?\[()]", unquoted(command))
):
    deny(command)

try:
    tokens = shlex.split(command)
except ValueError:
    deny(command)

# shlex reads `#` as an ordinary argument, but bash starts a comment at a
# word beginning with `#`, so the hook would check words bash never runs.
if any(t.startswith("#") for t in tokens):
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


GIT_READ = {
    "log", "show", "diff", "status", "blame", "ls-files", "rev-parse",
    "range-diff", "merge-base", "cherry",
}
# `git fetch` only from an explicit `origin`, for plain branch names: a bare
# `git fetch` uses the branch's configured remote (possibly a fork), options
# such as `--upload-pack` run commands, and refspecs (`a:b`, `+a`) overwrite
# local branches, so only these flags and `[A-Za-z0-9._/-]` names are allowed.
FETCH_FLAGS = {"-q", "--quiet", "--no-tags"}


def read_only_git_fetch(rest):
    positional = [t for t in rest if not t.startswith("-")]
    if any(t not in FETCH_FLAGS for t in rest if t.startswith("-")):
        return False
    if positional[:1] != ["origin"]:
        return False
    return all(re.fullmatch(r"[A-Za-z0-9._/-]+", t) for t in positional[1:])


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
        if tokens[1] == "fetch":
            return read_only_git_fetch(tokens[2:])
        return False
    if tokens[:2] == ["bundle", "show"]:
        return True
    if tokens[:2] == ["pnpm", "list"]:
        return "--parseable" in tokens and read_only_pnpm_list(tokens[2:])
    if tokens[:3] in (["gh", "pr", "view"], ["gh", "issue", "view"]):
        # `-R`/`--repo` or a URL argument would send the request (and any
        # data packed into the name) to an arbitrary host.
        return not any(
            t.startswith(("-R", "--repo")) or "://" in t for t in tokens[3:]
        )
    if not security_audit:
        return False
    # Scanner CLIs have many file-writing, network, and code-loading options
    # (e.g. `brakeman --create-config`, `pnpm audit --registry`), so only the
    # exact flags the security reviewer needs are allowed.
    if tokens[:1] == ["bin/brakeman"]:
        return set(tokens[1:]) <= BRAKEMAN_FLAGS
    if tokens[:1] == ["bin/bundler-audit"]:
        rest = tokens[2:] if tokens[1:2] == ["check"] else tokens[1:]
        return set(rest) <= BUNDLER_AUDIT_FLAGS
    if tokens[:2] == ["pnpm", "audit"]:
        return read_only_pnpm_audit(tokens[2:])
    return False


PNPM_LIST_FLAGS = {"--parseable", "-P", "--prod", "-D", "--dev"}


def read_only_pnpm_list(rest):
    # Package names are positional; options like `-C <dir>` or `--pnpmfile`
    # would load config or code from elsewhere, so only these are allowed.
    rest = list(rest)
    while rest:
        token = rest.pop(0)
        if token == "--depth":
            if not rest or not re.fullmatch(r"-?\d+|Infinity", rest.pop(0)):
                return False
        elif token.startswith("--depth="):
            if not re.fullmatch(r"-?\d+|Infinity", token.split("=", 1)[1]):
                return False
        elif token.startswith("-") and token not in PNPM_LIST_FLAGS:
            return False
    return True


BRAKEMAN_FLAGS = {
    "-q", "--quiet", "--no-pager", "--exit-on-warn", "--exit-on-error",
    "--no-exit-on-warn", "--no-exit-on-error",
}
BUNDLER_AUDIT_FLAGS = {"-q", "--quiet", "-v", "--verbose"}
PNPM_AUDIT_FLAGS = {"-P", "--prod", "-D", "--dev", "--json"}
AUDIT_LEVELS = {"low", "moderate", "high", "critical"}


def read_only_pnpm_audit(rest):
    rest = list(rest)
    while rest:
        token = rest.pop(0)
        if token == "--audit-level":
            if not rest or rest.pop(0) not in AUDIT_LEVELS:
                return False
        elif token.startswith("--audit-level="):
            if token.split("=", 1)[1] not in AUDIT_LEVELS:
                return False
        elif token not in PNPM_AUDIT_FLAGS:
            return False
    return True


if not allowed(tokens):
    deny(command)

print(json.dumps({"permissionDecision": "allow"}))
PYEOF

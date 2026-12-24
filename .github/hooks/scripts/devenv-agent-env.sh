# Sourced (not executed) at the start of every agent shell command: injected
# by the Copilot preToolUse hook (enforce-devenv-shell.sh) and via
# $CLAUDE_ENV_FILE under Claude Code.
# Agent shells are fresh, non-interactive processes that never run direnv, so
# this activates the repo's devenv environment instead. `devenv shell` is
# evaluated once and the variables it sets are cached in .devenv/agent-env.sh;
# later calls just source that cache. The cache is rebuilt when any devenv
# input file (or this script) changes.
#
# Sourced by bash 3.2 (macOS /bin/bash) or zsh, often with a minimal
# PATH that lacks devenv, so it locates the repo without BASH_SOURCE under zsh,
# looks for devenv in standard Nix profiles, and builds the cache in a bash
# subprocess (the `__DE_BUILD` branch below).

__DE_BASE_PATH=/usr/bin:/bin:/usr/sbin:/sbin

if [ -n "${__DE_BUILD:-}" ]; then
  # Build mode: run by bash as `__DE_BUILD=<cache> bash <this file> <devenv>`.
  # devenv runs from a clean environment so that variables leaked into the
  # calling shell (e.g. a DEVENV_ROOT without devenv's PATH) can't be mistaken
  # for ones devenv didn't change and dropped from the cache.
  __de_tmp="$__DE_BUILD.$$"
  if env -i HOME="$HOME" USER="${USER:-}" LOGNAME="${LOGNAME:-}" PATH="$__DE_BASE_PATH" AI_AGENT=1 \
    "$1" shell -- sh -c 'env -0 > "$1"' sh "$__de_tmp.env" >/dev/null 2>&1; then
    while IFS= read -r -d '' __de_kv; do
      __de_n="${__de_kv%%=*}"
      __de_v="${__de_kv#*=}"
      case "$__de_n" in
        '' | *[!A-Za-z0-9_]* | HOME | USER | LOGNAME | PWD | OLDPWD | SHLVL | _ | SHELL | __CF_* | AI_AGENT | TMP | TMPDIR | TEMP | TEMPDIR | NIX_BUILD_TOP) continue ;;
      esac
      # Store PATH as devenv's prefix on top of the caller's PATH, so the
      # cache doesn't strip the calling harness's own PATH entries, and only
      # add it when it isn't already there so re-sourcing is harmless.
      if [ "$__de_n" = PATH ]; then
        __de_p="${__de_v%":$__DE_BASE_PATH"}"
        printf 'case ":$PATH:" in *:%q:*) ;; *) export PATH=%q"${PATH:+:$PATH}" ;; esac\n' "$__de_p" "$__de_p"
        continue
      fi
      printf 'export %s=%q\n' "$__de_n" "$__de_v"
    done < "$__de_tmp.env" > "$__de_tmp"
    mv -f "$__de_tmp" "$__DE_BUILD"
    __de_rc=0
  else
    __de_rc=1
  fi
  rm -f "$__de_tmp" "$__de_tmp.env"
  exit "$__de_rc"
fi

if [ -n "${ZSH_VERSION:-}" ]; then
  eval '__de_self="${(%):-%x}"'
else
  __de_self="${BASH_SOURCE[0]}"
fi
__de_root="$(cd "$(dirname "$__de_self")/../../.." && pwd)"

# Always load the cache rather than trusting an existing DEVENV_ROOT: agent
# shells can inherit one from the editor without devenv's PATH. Re-loading is cheap and harmless
# (devenv's PATH entries are only added once).
{
  __de_cache="$__de_root/.devenv/agent-env.sh"
  __de_stale=
  [ -f "$__de_cache" ] || __de_stale=1
  for __de_f in devenv.nix devenv.yaml devenv.lock devenv.local.nix .envrc .ruby-version .github/hooks/scripts/devenv-agent-env.sh; do
    if [ -f "$__de_root/$__de_f" ] && [ "$__de_root/$__de_f" -nt "$__de_cache" ]; then
      __de_stale=1
    fi
  done
  # devenv modules imported by devenv.nix (e.g. nix/services/vnu.nix); find
  # rather than a glob so an unmatched pattern can't error under zsh.
  if [ -f "$__de_cache" ] && [ -n "$(find "$__de_root/nix" -name '*.nix' -newer "$__de_cache" 2>/dev/null | head -n 1)" ]; then
    __de_stale=1
  fi

  if [ -n "$__de_stale" ]; then
    __de_bin="$(command -v devenv 2>/dev/null)"
    for __de_f in "$HOME/.nix-profile/bin/devenv" /nix/var/nix/profiles/default/bin/devenv "/etc/profiles/per-user/${USER:-}/bin/devenv" /run/current-system/sw/bin/devenv; do
      [ -n "$__de_bin" ] && break
      [ -x "$__de_f" ] && __de_bin="$__de_f"
    done
    if [ -n "$__de_bin" ]; then
      mkdir -p "$__de_root/.devenv"
      (cd "$__de_root" && __DE_BUILD="$__de_cache" /bin/bash "$__de_self" "$__de_bin") ||
        echo "warning: failed to load devenv; run 'devenv shell' in $__de_root to see why" >&2
    elif [ -f "$__de_cache" ]; then
      echo "warning: devenv not found; using a stale devenv cache" >&2
    fi
  fi

  [ -f "$__de_cache" ] && . "$__de_cache"
  unset __de_cache __de_stale __de_f __de_bin
}
unset __DE_BASE_PATH __de_self __de_root

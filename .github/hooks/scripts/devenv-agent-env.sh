# Sourced (not executed) at the start of every agent `bash` tool call by the
# preToolUse hook in enforce-devenv-shell.sh. Agent shells are fresh,
# non-interactive processes that never run direnv, so this activates the
# repo's devenv environment instead. `devenv shell` is evaluated once and the
# variables it sets are cached in .devenv/agent-env.sh; later calls just source
# that cache. The cache is rebuilt when any devenv input file changes.
#
# Must stay compatible with bash 3.2 (macOS /bin/bash), which is what agents run.

if [ -z "${DEVENV_ROOT:-}" ] && command -v devenv >/dev/null 2>&1; then
  __de_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
  __de_cache="$__de_root/.devenv/agent-env.sh"
  __de_stale=
  [ -f "$__de_cache" ] || __de_stale=1
  for __de_f in devenv.nix devenv.yaml devenv.lock devenv.local.nix .envrc; do
    if [ -f "$__de_root/$__de_f" ] && [ "$__de_root/$__de_f" -nt "$__de_cache" ]; then
      __de_stale=1
    fi
  done

  if [ -n "$__de_stale" ]; then
    __de_tmp="$__de_cache.$$"
    mkdir -p "$__de_root/.devenv"
    if (cd "$__de_root" && AI_AGENT=1 devenv shell -- sh -c 'env -0 > "$1"' sh "$__de_tmp.env") >/dev/null 2>&1; then
      # Keep only variables devenv added or changed, skipping per-process ones.
      while IFS= read -r -d '' __de_kv; do
        __de_n="${__de_kv%%=*}"
        __de_v="${__de_kv#*=}"
        case "$__de_n" in
          '' | *[!A-Za-z0-9_]* | PWD | OLDPWD | SHLVL | _ | AI_AGENT | COPILOT_* | TMP | TMPDIR | TEMP | TEMPDIR | NIX_BUILD_TOP) continue ;;
        esac
        if __de_cur="$(printenv "$__de_n")" && [ "$__de_cur" = "$__de_v" ]; then
          continue
        fi
        printf 'export %s=%q\n' "$__de_n" "$__de_v"
      done < "$__de_tmp.env" > "$__de_tmp"
      mv -f "$__de_tmp" "$__de_cache"
    else
      echo "warning: failed to load devenv; run 'devenv shell' in $__de_root to see why" >&2
    fi
    rm -f "$__de_tmp" "$__de_tmp.env"
  fi

  [ -f "$__de_cache" ] && . "$__de_cache"
  unset __de_root __de_cache __de_stale __de_f __de_tmp __de_kv __de_n __de_v __de_cur
fi

---
name: devenv-environment
description: Day-to-day work in IRIDA Next git worktrees and devenv services, plus hook internals. Use when creating, provisioning, migrating, or removing a git worktree; when Postgres/Sapporo/vnu services, ports, WEB_PORT, or DB_SUFFIX databases misbehave; or when editing `.github/hooks/`, `bin/worktree`, or the reviewer-agent command restrictions.
tools: bash, rg, glob, view
---

# devenv Environment & Worktrees (IRIDA Next)

Core worktree and service rules (main checkout, shared services, `$WEB_PORT`, create/remove commands) are in `AGENTS.md` ("Environment (devenv.sh)"). This skill adds:

- **`DB_SUFFIX`** (set by `bin/worktree` in the worktree's gitignored `devenv.local.nix`): `config/database.yml` appends it to every development and test database name, so `db:prepare`, test resets and parallel test copies (`_<n>`) only touch this worktree's databases on the shared Postgres. Never touch another suffix's databases.
- **Create** with `bin/worktree`, not bare `git worktree add`: it also copies the gitignored `devenv.local.nix`, `config/master.key` and `config/credentials.yml.enc`. Humans using direnv run `direnv allow .` in the new worktree before `bin/setup --skip-server`.
- **Remove** with `bin/worktree remove [--force] <path>`: it also drops the worktree's databases, so services must be running.
- **Prune** databases left by worktrees removed any other way (editor cleanup, archiving an Agents session, bare `git worktree remove`, `rm -rf`) with `bin/worktree prune` (dry run) or `bin/worktree prune --yes` / `devenv tasks run worktree:prune` (runs `git worktree prune` and drops them).
- Hook changes must keep `test/hooks/` passing (`bin/rails test test/hooks`).

## Reference files

- [worktree-internals.md](worktree-internals.md) — read for isolated-services worktrees, port/index allocation and service readiness probes, re-provisioning or migrating old worktrees, database cleanup details, or the post-checkout hook.
- [hooks.md](hooks.md) — read when editing `.github/hooks/`, debugging why a command did or didn't get devenv, Claude Code's session hook, or the reviewer agents' `execute` allowlist.

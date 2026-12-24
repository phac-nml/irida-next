---
name: devenv-environment
description: Day-to-day work in IRIDA Next git worktrees and devenv services, plus hook internals. Use when creating, provisioning, migrating, or removing a git worktree; when Postgres/Sapporo/vnu services, ports, WEB_PORT, or DB_SUFFIX databases misbehave; or when editing `.github/hooks/`, `bin/worktree`, or the reviewer-agent command restrictions.
tools: bash, rg, glob, view
---

# devenv Environment & Worktrees (IRIDA Next)

Most work happens in a **linked git worktree**, not the main checkout. Core rules are in `AGENTS.md` ("Environment (devenv.sh)").

- **Shell:** commands already run from the worktree root with devenv loaded by the `preToolUse` hook. Don't `cd` to the root or source `devenv-agent-env.sh` yourself.
- **Main checkout:** the first entry of `git worktree list`. Never hard-code its path.
- **Services:** a worktree shares the main checkout's `postgres`, `sapporo` and `vnu` by default. Start them there (`devenv up -d` in the main checkout) and check them with `devenv processes status|logs|restart <name>`. Never run `devenv up` in a shared-mode worktree (it has nothing to start; use `devenv processes start app` for this checkout's `bin/dev`), and never in the foreground.
- **Per-worktree settings** (from `bin/worktree`, in the worktree's gitignored `devenv.local.nix`):
  - `WEB_PORT`: use `$WEB_PORT`, never assume 3000.
  - `DB_SUFFIX`: `config/database.yml` appends it to every development and test database name, so `db:prepare`, test resets and parallel test copies (`_<n>`) only touch this worktree's databases on the shared Postgres. Never touch another suffix's databases.
- **Create:** `bin/worktree <path> [<branch>]`, not bare `git worktree add` (it also copies `devenv.local.nix`, `config/master.key` and `config/credentials.yml.enc`). Then run `bin/setup --skip-server` inside it.
- **Remove:** `bin/worktree remove [--force] <path>` (also drops its databases; services must be running).
- Hook changes must keep `test/hooks/` passing (`bin/rails test test/hooks`).

## Reference files

- [worktree-internals.md](worktree-internals.md) — read for isolated-services worktrees, port/index allocation and service readiness probes, re-provisioning or migrating old worktrees, database cleanup details, or the post-checkout hook.
- [hooks.md](hooks.md) — read when editing `.github/hooks/`, debugging why a command did or didn't get devenv, Claude Code's session hook, or the reviewer agents' `execute` allowlist.

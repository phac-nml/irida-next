---
name: dev-server
description: Start, run, restart, preview, or stop the IRIDA Next app/dev server (`devenv processes start app`, `bin/dev`, foreman), find its port, or test it in a browser.
tools: bash, rg, view
---

# Dev Server (IRIDA Next)

1. **Pre-flight:** `devenv tasks run repo:preflight` (waits for Postgres, Sapporo, vnu; checks Rails, pnpm).
   - Services down: in a worktree (the usual case; shared services) → `devenv up -d` in the **main checkout** (first entry of `git worktree list`), never here. Only in the main checkout or an isolated-services worktree → `devenv up -d` here.
   - Missing/stale gems or JS packages: `bin/setup --skip-server`.
2. **Start** `devenv processes start app` — not plain `bin/dev`/`bin/rails server`. The opt-in `app` process (off under a bare `devenv up`) waits for Sapporo and `rails:db:prepare` (skipped unless migrations, `structure.sql` or seeds changed), then runs this checkout's `bin/dev`: foreman running `Procfile.dev`'s `web`, `css`, `js`, `worker` (GoodJob). It's ready once `/up` answers on `$WEB_PORT`.
3. **Port:** this worktree's `$WEB_PORT` (main's + 10 × index, e.g. 3010, set by `bin/worktree` via `lib.mkForce` in `devenv.local.nix`); only the main checkout defaults to 3000. Check `echo $WEB_PORT` — assuming 3000 hits the main checkout's server.
4. **Verify:** `curl -fsS http://localhost:${WEB_PORT:-3000}/up` (health check `bin/wait-for-web` also polls) before browser testing.
5. **Stop** with `devenv processes stop app` (shuts down all of `bin/dev`'s children). Never `pkill`/`killall` foreman, puma, or good_job — other checkouts' servers share the machine.
6. **Troubleshoot:** `devenv processes logs app` for foreman's `web`/`css`/`js`/`worker` output; `devenv processes logs <name>` for services; port in use → likely this checkout's earlier server (`lsof -i :${WEB_PORT:-3000}` for the PID); DB errors → `devenv tasks run rails:db:prepare`.

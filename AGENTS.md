# AGENTS.md

## Project Overview

**IRIDA Next** is PHAC-NML's open-source bioinformatics platform for storing, managing, and analyzing (via Nextflow) genomic sequences and metadata.

- **Stack:** Rails 8.1 (Ruby 3.4.x), PostgreSQL 18 (`hstore`, `pg_trgm`), GoodJob, Ransack, Pagy.
- **Auth:** Devise + OmniAuth (Entra ID, SAML); authorization via `action_policy` (`app/policies/`, inheriting `ApplicationPolicy`), not Pundit/CanCanCan.
- **Frontend:** ViewComponent (prefer `Pathogen::*` from the `pathogen_view_components` gem), Turbo, Stimulus, Tailwind CSS v4, bundled with **esbuild** — not Import Maps (no `config/importmap.rb`).
- **APIs:** GraphQL (`graphql` + `action_policy-graphql`) plus Rails controllers/JSON.
- **Data integrity:** `paranoia` (soft delete), `logidze` (audit history). **Feature flags:** Flipper (`config/features.yml`).
- **Workflows:** Nextflow (pinned in `devenv.nix`) via GA4GH WES (`sapporo-service`, `http://localhost:1122`).
- **Environment:** `devenv.sh` (Nix) manages runtimes, packages, databases, and background processes.

## Code Philosophy

37signals/Omakase-inspired: favor the obvious, conventional solution; keep code boring and easy to delete. RuboCop uses `rubocop-rails-omakase` (double quotes, `[ a, b ]` spacing), which disables `Metrics` and most `Rails` cops — passing it doesn't mean code is well-sized or idiomatic.

- **Majestic monolith.** Never propose extracting internal features into separate services.
- **Fat models, skinny controllers.** Domain logic goes in models/`app/models/concerns`; controllers handle strong params, auth, and rendering.
- **`app/services/` is legacy debt.** Add no services or `Base*Service` subclasses; logic goes in models/concerns. When substantially changing a service, move its logic there and leave a thin delegator (or delete it). Only Nextflow/GA4GH WES orchestration stays a service. When migrating, never drop an `authorize!` or `authorized_scope` — move it to the controller or GraphQL mutation ([steps](.github/skills/authorization/migrating-service-auth.md)). `app/forms/` isn't part of this debt.
- **No premature abstraction.** No "just in case" interfaces, strategies, or base classes; duplicate across two call sites, abstract on the third.
- **Minitest + `test/fixtures`**, not factories or heavy mocking; `mocha` only for narrow interaction tests (e.g. asserting an external call happened).
- **Hotwire-first.** Server-rendered HTML; JavaScript is a sprinkle, not a client-side framework.
- **Deployment-neutral.** Deployed as Docker containers built from the `Dockerfile`; any auth method or storage service, possibly scaled out. See the [deployment-and-auth skill](.github/skills/deployment-and-auth/SKILL.md).

**Deliberate divergences** (public-health/government deployment, regulated data, bioinformatics); don't "fix" them toward 37signals defaults: Devise + OmniAuth (enterprise SSO required), GraphQL (external tooling needs a typed API), `action_policy` (complex multi-tenant roles), `paranoia` + `logidze` (provenance/compliance), Flipper (per-organization rollout), GoodJob over `solid_queue` (not worth migrating), and `devenv.sh`/Nix (operational tooling).

## Environment (`devenv.sh`)

- Shell commands already run from the repo/worktree root with devenv loaded by the `preToolUse` hook, which prepends `. .github/hooks/scripts/devenv-agent-env.sh` (absolute path if the session cwd isn't the root). Don't `cd` to the root or source `devenv-agent-env.sh` yourself (don't copy that line from earlier commands); run commands as-is (e.g. `bin/rails test`). Without devenv (e.g. cloud sandbox) commands run unwrapped.
- **Never run `devenv up`, `bin/dev`, or `bin/rails server` in the foreground.** Manage `postgres`, `sapporo`, `vnu` (test HTML validator) with `devenv processes status|logs|restart <name>`; run the app per the [dev-server skill](.github/skills/dev-server/SKILL.md).
- **Playwright:** Nix provides Chromium; never run `pnpm exec playwright install`.
- **Worktrees (the normal case):** you're probably in a linked worktree; the main checkout is the first entry of `git worktree list` (never hard-code its path).
  - It shares the main checkout's Postgres/Sapporo/vnu by default: start them there (`devenv up -d`) and never run `devenv up` in a shared-mode worktree.
  - It has its own `WEB_PORT` and `DB_SUFFIX` (set by `bin/worktree` in `devenv.local.nix`): use `$WEB_PORT`, never assume 3000, and never touch other worktrees' databases.
  - Create with `bin/worktree <path> [<branch>]` (not bare `git worktree add`), then `bin/setup --skip-server` inside it; remove with `bin/worktree remove [--force] <path>`. Databases of worktrees removed any other way linger in the shared Postgres: `bin/worktree prune` lists them, `--yes` drops them.
- More (isolated services, hook internals, reviewer-agent restrictions): [devenv-environment skill](.github/skills/devenv-environment/SKILL.md). Hook changes must keep `test/hooks/` passing.

## Essential Commands

- **Setup (idempotent):** `bin/setup --skip-server` — agents must always pass `--skip-server` (otherwise it starts a blocking dev server). Also the fix for missing-gem or missing-`pnpm`-package errors.
- **Tests:** single file `bin/rails test <file>`; all `bin/rails test`; system `bin/rails test:system`; JS `pnpm test:js` (`pnpm test:js:coverage` before a PR).
- **Fast checks:** `devenv tasks run ci:fast` (RuboCop + `bin/rails test`) or `devenv tasks run rails:test:targeted` (skips if nothing relevant changed).
- **Lint before finishing:** `devenv tasks run repo:lint` (per-tool commands in the ci-and-testing skill; `pnpm run herb:*`, not `bundle exec herb`); `bundle exec i18n-tasks normalize` after any locale change.
- **Broken environment:** `devenv tasks run repo:preflight` before guessing from errors.

CI parity (`.github/workflows/ci.yml` is authoritative; `bin/ci` is only a subset), security scanners, and all devenv tasks: [ci-and-testing skill](.github/skills/ci-and-testing/SKILL.md).

## Conventions

- **UI:** prefer `Pathogen::*` (source: `bundle show pathogen_view_components`); app components live in `app/components/`. Never add `Viral::*` components (legacy) — replace `Viral::*` call sites with `Pathogen::*` when touching them. Use semantic, accessible HTML; preview components in Lookbook, not ad hoc pages.
- **i18n:** never hardcode user-facing strings in controllers, models, components, or views; add English and French translations in the appropriate locale files under `config/locales/` (`test/i18n_test.rb` fails on missing keys).
- **JavaScript:** `pnpm` only (`pnpm-lock.yaml` is the source of truth); Vitest tests per [docs/testing/javascript.md](docs/testing/javascript.md).
- **Feature flags:** follow existing `admin_manageable`/`enable_in_development` conventions in `config/features.yml`.
- **Data integrity:** destroying a `paranoia` record soft-deletes it — use `with_deleted`/`only_deleted` rather than querying around them. Don't bypass `logidze` (`has_logidze`) with raw SQL writes to audited columns.

Area rules in [.github/instructions/](.github/instructions/) load by path (`rails8`, `jobs`, `turbo-stimulus`, `tailwind`, `esbuild`, `view-helpers`). Domain map: [domain-model](.github/skills/domain-model/SKILL.md) (service-migration scope in its [code-map](.github/skills/domain-model/code-map.md)); feature checklist: [feature-recipe](.github/skills/feature-recipe/SKILL.md); enforcing access: [authorization](.github/skills/authorization/SKILL.md).
### Background Jobs

- Every job in `app/jobs` must be idempotent: include `ActiveJob::Continuable`, split the work into `step`s with cursors, and make sure any work repeated after a retry, interruption, or resume is safe to run again.
- Job tests (`test/jobs/`, using `ActiveJob::Continuation::TestHelper`) must cover each idempotency edge case: interruption after each step, interruption mid-step at a cursor, running twice, failure and retry, and exactly-once external side effects. See [active-job.instructions.md](.github/instructions/active-job.instructions.md).

## Search Scope (All Agents)

Applies to every agent and subagent:

- Search only inside this repository. Never search, glob, or grep from `/` or outside it (e.g. `/nix/store`, global `node_modules`), never run bare `gem`/`npm`/`find` across the filesystem, and never fall back to a filesystem-wide search when a repository search finds nothing.
- For dependency source, resolve its path first then read only within it: `bundle show <gem>`; `pnpm list <pkg> --parseable` (plain `pnpm list` prints only versions) or `node_modules/<pkg>`.

## Boundaries & Restrictions

- **Don't modify Nix lockfiles** (`devenv.lock`, `flake.lock`) unless explicitly asked to upgrade environment dependencies.
- **Don't commit secrets** or local `.env` overrides.
- **Never edit `db/structure.sql` by hand** (`schema_format = :sql`; there is no `db/schema.rb`): use `bin/rails generate migration …` and `bin/rails db:migrate`.
- **Git:** default branch `main`. To bring a PR branch up to date, rebase and force-push only a branch you alone work on (or after its authors agree); otherwise merge `main` into it ([contributor guide](docs-site/docs/development/development_processes/pull_request_workflow.md)). Never `git pull`/merge to reconcile with a force-pushed upstream. Force-push only with a lease pinned to the recorded upstream head (`--force-with-lease=<branch>:<sha>`, never bare `--force-with-lease` or `--force`). Steps: [pr-branch-sync skill](.github/skills/pr-branch-sync/SKILL.md).
- **PR review comments:** never resolve or delete them (including in act-on-feedback); resolving is up to the commenter. Once the fix is pushed, reply to each comment on GitHub with the commit hash that addressed it (`gh api -X POST repos/phac-nml/irida-next/pulls/<n>/comments/<id>/replies -f body=…`); a reply in the agent session's local comment thread doesn't reach the PR.

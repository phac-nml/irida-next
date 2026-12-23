# AGENTS.md

## Project Overview

**IRIDA Next** is PHAC-NML's open-source bioinformatics platform for storing, managing, and analyzing (via Nextflow) genomic sequences and metadata.

- **Stack:** Rails 8.1 (Ruby 3.4.x), PostgreSQL 18 (`hstore`, `pg_trgm`), GoodJob, Ransack, Pagy.
- **Auth:** Devise + OmniAuth (Entra ID, SAML); authorization via `action_policy` (`app/policies/`), not Pundit/CanCanCan.
- **Frontend:** ViewComponent (prefer `Pathogen::*` from the `pathogen_view_components` gem), Turbo, Stimulus, Tailwind CSS v4, bundled with **esbuild** — not Import Maps (no `config/importmap.rb`).
- **APIs:** GraphQL (`graphql` + `action_policy-graphql`) plus Rails controllers/JSON.
- **Data integrity:** `paranoia` (soft delete), `logidze` (audit history). **Feature flags:** Flipper (`config/features.yml`).
- **Workflows:** Nextflow (pinned in `devenv.nix`) via GA4GH WES (`sapporo-service`, `http://localhost:1122`).
- **Environment:** `devenv.sh` (Nix) manages runtimes, packages, databases, and background processes.
- **Default branch:** `main` — branch, diff, and open PRs against it unless told otherwise.

## Code Philosophy

37signals/Omakase-inspired: favor the obvious, conventional solution; keep code boring and easy to delete. `.rubocop.yml` inherits `rubocop-rails-omakase`, so style failures (double quotes, `[ a, b ]` spacing) reflect this. Omakase disables the `Metrics` and most `Rails` cops, so passing RuboCop doesn't mean code is well-sized or idiomatic — use judgment.

- **Majestic monolith.** Never propose extracting internal features into separate services.
- **Fat models, skinny controllers.** Domain logic goes in models/`app/models/concerns`; controllers handle strong params, auth, and rendering.
- **`app/services` is for orchestration only:** multi-model transactions or external systems (e.g. submitting to Nextflow/WES). Single-model logic belongs on the model or in a concern.
- **No premature abstraction.** No "just in case" interfaces, strategies, or base classes; duplicate across two call sites, abstract on the third.
- **Minitest + `test/fixtures`**, not factories or heavy mocking; `mocha` only for narrow interaction tests (e.g. asserting an external call happened).
- **Hotwire-first.** Server-rendered HTML; JavaScript is a sprinkle, not a client-side framework.

**Deliberate divergences** — domain requirements (public-health/government deployment, regulated data, bioinformatics integration); don't "fix" them toward 37signals defaults: Devise + OmniAuth (enterprise SSO required), GraphQL (external tooling needs a typed API), `action_policy` (complex multi-tenant roles), `paranoia` + `logidze` (provenance/compliance), Flipper (per-organization rollout), GoodJob over `solid_queue` (not worth migrating), and `devenv.sh`/Nix (operational tooling).

## Environment (`devenv.sh`)

- Shell commands already run from the repo/worktree root with devenv loaded automatically by the `preToolUse` hook, which prepends a `. .github/hooks/scripts/devenv-agent-env.sh` line (or its absolute path when the session cwd isn't the repo root). Don't `cd` to the repo root or source `devenv-agent-env.sh` yourself (don't copy that line from earlier commands); just run commands as-is (e.g. `bin/rails test`). Without devenv installed (e.g. cloud sandbox) commands run unwrapped.
- **Never run `devenv up` in the foreground.** Manage `postgres`, `sapporo-service`, and `vnu` (HTML validator for tests) with `devenv processes status`, `devenv processes logs <name>`, `devenv processes restart <name>`. Run the dev server with `devenv processes start app` (this checkout's `bin/dev`), not a bare `bin/dev`.
- **Playwright:** Nix provides Chromium; never run `pnpm exec playwright install`.
- **Worktrees:** create with `bin/worktree <path> [<branch>]` (not bare `git worktree add`), then run `bin/setup --skip-server` in it; remove with `bin/worktree remove [--force] <path>`. Worktrees share the main checkout's Postgres/Sapporo/vnu by default, so start services there (`devenv up -d`) and never run `devenv up` in a shared-mode worktree.
- Hook internals, reviewer-agent command restrictions, isolated-services worktrees, ports, and `DB_SUFFIX` databases: [devenv-environment skill](.github/skills/devenv-environment/SKILL.md). Hook changes must keep `test/hooks/` passing.

## Essential Commands

- **Setup (idempotent):** `bin/setup --skip-server` — agents must always pass `--skip-server` (otherwise it starts a blocking dev server). Also the fix for missing-gem or missing-`pnpm`-package errors.
- **Tests:** single file `bin/rails test test/models/sample_test.rb`; all `bin/rails test`; system `bin/rails test:system`; JS `pnpm test:js` (`pnpm test:js:coverage` before opening a PR).
- **Fast checks:** `devenv tasks run ci:fast` (RuboCop + `bin/rails test`) or `devenv tasks run rails:test:targeted` (skips if nothing relevant changed).
- **Lint before finishing:** `devenv tasks run repo:lint`, or per tool on modified files: `bundle exec rubocop -A`, `pnpm run herb:format|herb:lint <files>` (not `bundle exec herb`), `pnpm eslint --fix`, `pnpm prettier --write <files>`, and `bundle exec i18n-tasks normalize` after any locale change.
- **Broken environment:** `devenv tasks run repo:preflight` before guessing from errors.

CI parity (`.github/workflows/ci.yml` is authoritative; `bin/ci` is only a subset), security scanners, and all devenv tasks: [ci-and-testing skill](.github/skills/ci-and-testing/SKILL.md).

## Conventions

- **UI:** prefer `Pathogen::*` (source: `bundle show pathogen_view_components`); app components live in `app/components/`. Never add `Viral::*` components (legacy) — replace `Viral::*` call sites with `Pathogen::*` when touching them. Use semantic, accessible HTML; preview components in Lookbook, not ad hoc pages.
- **Authorization:** policies inherit `ApplicationPolicy < ActionPolicy::Base`; GraphQL uses `action_policy-graphql`.
- **i18n:** never hardcode user-facing strings in controllers, models, components, or views; add keys to `config/locales/en.yml` (and other locale files as applicable).
- **JavaScript:** `pnpm` only (`pnpm-lock.yaml` is the source of truth); Vitest tests per [docs/testing/javascript.md](docs/testing/javascript.md).
- **Feature flags:** follow existing `admin_manageable`/`enable_in_development` conventions in `config/features.yml`.
- **Data integrity:** destroying a `paranoia` record soft-deletes it — use `with_deleted`/`only_deleted` rather than querying around them. Don't bypass `logidze` (`has_logidze`) with raw SQL writes to audited columns.

Area rules in [.github/instructions/](.github/instructions/) load automatically by path: `rails8` (Ruby), `turbo-stimulus` (Hotwire), `tailwind` (styles), `esbuild` (JS bundling), `view-helpers` (views, helpers, components).

## Search Scope (All Agents)

Applies to every agent and subagent, including those in `.github/agents/`:

- Search only inside this repository. Never search, glob, or grep from `/` or outside it (e.g. `/nix/store`, `/usr/lib/ruby`, global `node_modules`), never run bare `gem`/`npm`/`find` across the filesystem, and never fall back to a filesystem-wide search when a repository search finds nothing.
- For dependency source, resolve its path first (deps installed via `bin/setup`), then read only within it: `bundle show <gem>`; `pnpm list <pkg> --parseable` (plain `pnpm list` prints only versions) or `node_modules/<pkg>`.

## Boundaries & Restrictions

- **Don't modify Nix lockfiles** (`devenv.lock`, `flake.lock`) unless explicitly asked to upgrade environment dependencies.
- **Don't commit secrets** or local `.env` overrides.
- **Never edit `db/structure.sql` by hand** (`schema_format = :sql`; there is no `db/schema.rb`): use `bin/rails generate migration …` and `bin/rails db:migrate`.

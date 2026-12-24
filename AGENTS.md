# AGENTS.md

## Project Overview

**IRIDA Next** is an open-source bioinformatics platform built by PHAC-NML for the storage, management, and Nextflow-based analysis of genomic sequences and metadata.

- **Backend:** Ruby on Rails 8.1 (Ruby 3.4.x), PostgreSQL 18 (`hstore` and `pg_trgm` extensions).
- **Authentication/Authorization:** Devise + OmniAuth (Entra ID, SAML); authorization via `action_policy` (`app/policies/`), not Pundit or CanCanCan.
- **Frontend:** ViewComponent (prefer `Pathogen::*` from the `pathogen_view_components` gem), Stimulus, Turbo, Tailwind CSS v4, bundled with **esbuild** (not Import Maps — there is no `config/importmap.rb`).
- **APIs:** GraphQL (`graphql` + `action_policy-graphql`), plus Rails controllers/JSON.
- **Background jobs:** GoodJob.
- **Data integrity/audit:** `paranoia` for soft deletion, `logidze` for audit history.
- **Feature flags:** Flipper, defined in `config/features.yml`.
- **Search/pagination:** Ransack, `search_syntax`, Pagy.
- **Workflow Execution:** Nextflow (pinned via `devenv.nix`) through GA4GH WES (`sapporo-service` on `http://localhost:1122`).
- **Environment:** `devenv.sh` (Nix) manages all runtimes, system packages, databases, and background processes.
- **Default branch:** `main`. Branch, diff, and open pull requests against `main` unless a task explicitly directs otherwise.

---

## Code Philosophy

This project follows a 37signals/Omakase-inspired approach to Rails: favor the obvious, conventional solution over a generic or configurable one, and keep the codebase boring and easy to delete. `.rubocop.yml` enforces this directly via `inherit_gem: rubocop-rails-omakase`, so RuboCop failures on style (e.g. double-quoted strings, spaced array literal brackets) reflect this philosophy, not arbitrary preference. Note that Omakase disables the `Metrics` cop department (no method-length/complexity checks) and most of the `Rails` department — RuboCop passing does not by itself mean a method/class is well-sized or idiomatic Rails; apply the other principles below by judgment.

- **Majestic monolith.** One Rails app. Do not propose extracting internal features into separate services or microservices.
- **Fat models, skinny controllers.** Put domain logic in the model via `app/models/concerns`, not in controllers. Controllers stay focused on request/response concerns (strong params, auth, rendering).
- **`app/services` is for orchestration, not a default landing spot.** Reach for a service object only when an operation coordinates multiple models/records in a transaction or talks to an external system (e.g., submitting a workflow run to Nextflow/WES). If the logic belongs to a single model, add a method or concern instead of creating a service.
- **Avoid premature abstraction.** Don't introduce a new interface, strategy pattern, or base class "just in case." Duplicate small amounts of logic across two call sites before abstracting on the third.
- **Minitest + fixtures, not factories or heavy mocking.** Use `test/fixtures` for test data; reserve `mocha` for narrow interaction tests (e.g., verifying an external call happened), not as a substitute for exercising real objects.
- **Hotwire-first.** Server-rendered HTML with Turbo/Stimulus is the default; JavaScript is a sprinkle on top, not a client-side framework (see [turbo-stimulus.instructions.md](.github/instructions/turbo-stimulus.instructions.md)).

### Deliberate Divergences from 37signals/Omakase Defaults

The following choices intentionally depart from typical 37signals conventions. These are requirements driven by this project's domain (public-health/government deployment, regulated scientific data, bioinformatics tooling integration) — do not "fix" them toward the more minimal 37signals defaults:

- **Devise + OmniAuth (Entra ID, SAML), not rolled-your-own `has_secure_password` auth.** Enterprise SSO federation is a hard requirement for institutional deployments.
- **GraphQL API (`graphql` + `action_policy-graphql`), not plain JSON controllers only.** External bioinformatics tooling and pipeline integrations depend on a typed, queryable API surface.
- **`action_policy`, not a hand-rolled authorization check.** The multi-tenant, role-based access model (samples/projects/groups/workflow executions) is complex enough to warrant a structured policy framework.
- **`paranoia` (soft delete) and `logidze` (audit history).** Data provenance and non-destructive deletion are compliance requirements for scientific/regulatory data, not a style preference.
- **Flipper feature flags.** Multi-institution deployments need gradual, per-organization feature rollout, unlike a single-tenant SaaS product.
- **GoodJob, not `solid_queue`.** Functionally similar (both Postgres-backed); not worth migrating, but noted as a minor, acceptable divergence.
- **`devenv.sh`/Nix-managed environment, not a Kamal-only deploy story.** This is operational tooling, orthogonal to the code-philosophy principles above.

---

## Environment (`devenv.sh`)

Agent `bash` commands run inside the project's devenv environment automatically: a `preToolUse` hook ([.github/hooks/enforce-devenv-shell.json](.github/hooks/enforce-devenv-shell.json)) prepends a line sourcing [.github/hooks/scripts/devenv-agent-env.sh](.github/hooks/scripts/devenv-agent-env.sh), which loads a cached copy of the devenv environment (cache: `.devenv/agent-env.sh`, rebuilt when `devenv.nix`, `devenv.yaml`, `devenv.lock`, `devenv.local.nix`, `.envrc`, `.ruby-version` (read by `devenv.nix`'s `languages.ruby.versionFile`), a devenv module under `nix/`, or the loader script itself changes). A `sessionStart` hook in the same file runs [.github/hooks/scripts/copilot-session-env.sh](.github/hooks/scripts/copilot-session-env.sh) to build that cache up front, so the first command doesn't pay for `devenv shell`. Run commands as-is (e.g. `bin/rails test`, `git status`). You will see that `. …/devenv-agent-env.sh` line at the top of your executed commands — the hook added it; it is expected, don't remove or retype it. The hook only rewrites the command and returns no `permissionDecision`, so normal tool approval still applies. It fails open, leaving the command unchanged, if it can't parse the tool call, if `python3` is missing, or if devenv isn't installed (e.g. the cloud agent sandbox); in those cases commands run without the devenv environment.

Under Claude Code (which doesn't read `.github/hooks`), a `SessionStart` hook in [.claude/settings.json](.claude/settings.json) runs [.github/hooks/scripts/claude-session-env.sh](.github/hooks/scripts/claude-session-env.sh) instead, which makes Claude source the same loader before every command via `$CLAUDE_ENV_FILE`; no line is injected.

The read-only reviewer agents (`.github/agents/irida-next-reviewer.agent.md`, `irida-next-security-reviewer.agent.md`) keep `execute` for local git inspection and the security scanners, which no agent-file `tools:` list can restrict per command. Their agent-scoped `preToolUse` hook, [.github/hooks/scripts/restrict-reviewer-execute.sh](.github/hooks/scripts/restrict-reviewer-execute.sh), allows only a single allowlisted command. It denies chaining (newlines, `;`, `&`, `|`), substitution, redirection, `$`/brace expansion, env-var prefixes, and mutating flags (e.g. `git branch -D`, `--output`). It strips only the exact loader line that `enforce-devenv-shell.sh` emits. Changes to either hook must keep [test/hooks/](test/hooks/) passing.

1. **Never run `devenv up` in the foreground:** Manage background services (`postgres`, `sapporo-service`, `vnu` — the local W3C HTML validator used by system tests) using structured process commands:
   - Check status: `devenv processes status`
   - View logs: `devenv processes logs <process-name>`
   - Restart service: `devenv processes restart <process-name>`
2. **Playwright & Browsers:** Nix provides Chromium/Playwright via `PLAYWRIGHT_BROWSERS_PATH` and `PLAYWRIGHT_SKIP_VALIDATE_HOST_REQUIREMENTS=true`. Never run `pnpm exec playwright install` to download external browser binaries.

### Git Worktrees

- **Prefer `bin/worktree <path> [<branch>]` to create a worktree**, not a bare `git worktree add`. `devenv.local.nix`, `config/master.key`, and `config/credentials.yml.enc` are all gitignored (this app manages credentials outside of git), so plain `git worktree add` leaves a new checkout without per-developer devenv overrides or the encrypted credentials; `bin/worktree` copies all three over.
- **Linked worktrees share the main checkout's Postgres, Sapporo/WES, and `vnu` HTML validator by default.** `bin/worktree` writes a `lib.mkForce` block into the worktree's `devenv.local.nix` that disables its own Postgres (`services.postgres.enable`), Sapporo (`services.sapporo.enable`, from the `sapporo-service` devenv input), and vnu (`services.vnu.enable`, from the [nix/services/vnu.nix](nix/services/vnu.nix) module), pins `DB_PORT`/`GA4GH_WES_URL`/`VALIDATOR_PORT` to the main checkout's (its `devenv.local.nix` port overrides, else `5432`/`1122`/`8888`), and sets `DB_SUFFIX` to `_<sanitized worktree name>` (hash-truncated to fit Postgres's 63-byte limit), which `config/database.yml` appends to every development/test database name. Each worktree still gets its own Rails `WEB_PORT` (main's + 10 × its worktree index, honored by `Procfile.dev`; the index is the lowest one not already claimed by another worktree's `devenv.local.nix` block, so it stays stable as worktrees come and go). The main checkout's `DB_SUFFIX` is empty, so its database names are unchanged.
- **The main checkout must be running services** (`cd <main checkout> && devenv up -d`; check with `devenv processes status postgres`/`sapporo`/`vnu`). Don't run `devenv up` in a shared-mode worktree: it has nothing to start there (Postgres, Sapporo, and vnu are all disabled services, none reserving the main checkout's ports), and this worktree's `bin/dev` runs via `devenv processes start app`. Worktrees provisioned before Sapporo and vnu became services still disable them with `processes.sapporo.start.enable`/`processes.vnu.start.enable`; `devenv.nix` still honours that, but re-run `bin/worktree <path>` to switch them to the current block. Tasks that need services depend on `services:postgres:ready`/`services:sapporo:ready`/`services:vnu:ready` in `devenv.nix`, which wait on the local process only when it's enabled and otherwise probe `pg_isready -p $DB_PORT` / `$GA4GH_WES_URL/service-info` / `http://127.0.0.1:$VALIDATOR_PORT/`, failing fast with "Start services in the main checkout: …" if they're down. Since Sapporo runs on the same host and Active Storage's Disk service uses absolute paths, the shared Sapporo reads each worktree's files directly.
- **Isolated services** (for branches that change the Postgres/Sapporo/Nextflow versions or Postgres's `initialScript`): `bin/worktree --isolated-services <path> [<branch>]` (or `WORKTREE_ISOLATED_SERVICES=1 git worktree add …` for the hook path) instead writes per-worktree port overrides (main's Postgres/Sapporo/vnu/Rails ports + 10 × the same worktree index) and no `DB_SUFFIX`; run `devenv up -d` in that worktree. `devenv.nix` derives `DB_PORT`, `GA4GH_WES_URL`, and `VALIDATOR_PORT` from those ports.
- **Strict ports:** `devenv.yaml` sets `strict_ports: true`, so `devenv up` fails on a port that's already in use instead of quietly allocating the next free one, which would no longer match the ports pinned in `DB_PORT`/`GA4GH_WES_URL`/`VALIDATOR_PORT` or in other worktrees' `devenv.local.nix`.
- **Re-provisioning and migrating:** `bin/worktree <path>` on an existing worktree skips `git worktree add` and replaces its `bin/worktree` block in place (the mode follows the flag, so omitting `--isolated-services` switches back to shared). To migrate a worktree created before shared services existed, re-run `bin/worktree <path>` for it (from any checkout), then `bin/rails db:prepare` in it to create its suffixed databases.
- **Cleanup:** `bin/worktree remove [--force] <path>` runs `git worktree remove` and then drops that worktree's `irida_next_*<DB_SUFFIX>` databases (including parallel-test `_N` copies) from the shared Postgres, skipping any name that also matches another live worktree's suffix. If that Postgres is unreachable, it removes nothing and tells you to start services in the main checkout and run it again. Isolated worktrees' databases live in their own `.devenv/state` and go away with the worktree.
- **Pruning orphans:** worktrees removed any other way (VS Code's worktree cleanup, archiving an Agents session, a bare `git worktree remove`, `rm -rf`) leave their databases on the shared Postgres. Git and VS Code have no removal hook, and the worktree's `devenv.local.nix` (and its `DB_SUFFIX`) goes away with it, so clean these up afterwards with `bin/worktree prune`. It lists every suffixed dev/test database that no live worktree's `DB_SUFFIX` accounts for. `bin/worktree prune --yes` (or `devenv tasks run worktree:prune`) runs `git worktree prune` and drops them. It never touches the main checkout's unsuffixed databases, their parallel-test copies (`irida_next_test_3`), or production names: `db_suffix` always starts a suffix with `_` and a letter (digit-led worktree names get a `wt_` prefix), so `_<digit>` after a base name always means a parallel-test copy. A dry-run summary is printed when the post-checkout hook provisions a new worktree (silently skipped if Postgres is unreachable) and by `bin/setup` in the primary checkout. Without `--yes`, `prune` changes nothing.
- After creating a worktree, run `bin/setup --skip-server` in it (humans using direnv: run `direnv allow .` first).
- A `post-checkout` git hook (`.lefthook/post-checkout/worktree_setup.rb`, installed repo-wide by `bin/setup`'s `lefthook install` into the shared `core.hooksPath`) runs the same provisioning automatically for worktrees created by other means — e.g. a bare `git worktree add`, or an editor's built-in worktree creation (which doesn't invoke `bin/worktree`). It detects a brand-new linked worktree by checking that Git's previous-HEAD hook argument is the null SHA and that `.git` in the new working directory is a pointer file rather than a directory, then runs the same logic as `bin/worktree` (shared via `bin/worktree_setup.rb`). Both paths are idempotent and always replace an existing `bin/worktree` block (e.g. one copied over from the worktree it was created from) with the new worktree's own, so running `bin/worktree` after the hook already fired is a no-op. `bin/worktree` can also be run from a linked worktree: both paths base the new worktree on the primary checkout's files.

---

## Essential Commands

### Setup & Dependencies

- **Full environment bootstrap (idempotent):** `bin/setup --skip-server` (installs gems/JS deps, git hooks, syncs icons, builds JS, prepares DB; omit `--skip-server` only when a human wants the dev server to start afterward — agents should always pass `--skip-server` to avoid launching a foregrounded, blocking server process)
- **Install Ruby gems only:** `bundle install`
- **Install JS dependencies only:** `pnpm install`
- **Prepare database (dev & test):** `bin/rails db:prepare`
- **Build JS assets:** `pnpm build` (esbuild; see `esbuild.config.mjs`)
- **Fix bundle/pnpm errors:** If a command fails with gem/`bundle` errors (missing gems, version mismatches) or `pnpm` errors (missing packages), run `bin/setup --skip-server` to reinstall Ruby gems and JS dependencies without starting the dev server afterward.

### Testing

- **Rails unit/integration tests:** `bin/rails test`
- **Single Rails test file:** `bin/rails test test/models/sample_test.rb`
- **Rails system tests (Capybara + Playwright):** `bin/rails test:system` (add `HEADLESS=false` to watch the browser)
- **JavaScript unit tests (Vitest + Testing Library):** `pnpm test:js` (fast feedback) or `pnpm test:js:coverage` (required before opening a PR; CI enforces per-file coverage thresholds). See [docs/testing/javascript.md](docs/testing/javascript.md) for Stimulus controller test conventions (lifecycle, mocking, coverage rules).
- **CI parity:** [.github/workflows/ci.yml](.github/workflows/ci.yml) is the authoritative definition of CI. `bin/ci` (see `config/ci.rb`) is only a local subset: setup, RuboCop, Bundler Audit, Brakeman, `bin/rails test`, `bin/rails test:system`, and a seed replant check (the replant check is local-only; `ci.yml` doesn't run it). Run the smallest subset relevant to your change rather than the whole script. `bin/ci` does **not** cover these `ci.yml` checks, so run them separately when relevant:
  - JS unit tests with per-file coverage thresholds (when JS changed): `pnpm test:js:coverage`
  - Herb ERB lint and format check (CI checks only changed `.erb` files): `pnpm run herb:lint <files>` and `pnpm run herb:format:check <files>`
  - JS dependency audit (when JS dependencies changed): `pnpm audit --prod --audit-level critical`
  - Sapporo/WES integration test (needs the `sapporo` devenv process running; it skips itself otherwise): `bin/rails test test/integration/sapporo/integration_sapporo_test.rb`
  - CI's unit/integration job runs with `DEFAULT_TEST_EXCLUDE='test/{system,integration/sapporo,dummy,fixtures}/**/*_test.rb'`, so the Sapporo test runs only in its own job. A plain local `bin/rails test` uses Rails' default exclude (`test/{system,dummy,fixtures}/**/*_test.rb`) and so also picks up the Sapporo test; set that variable to mirror CI exactly.

### Linting & Formatting (Matches `lefthook.yml`)

Run these checks on modified files before finishing a task:

- **Ruby (RuboCop):** `bundle exec rubocop -A`
- **ERB templates (Herb):** `pnpm run herb:format <files>` and `pnpm run herb:lint <files>` (the `@herb-tools/*` npm packages that CI and lefthook use; don't use `bundle exec herb`, as that gem is only a transitive `reactionview` dependency and its version can differ)
- **JavaScript (ESLint):** `pnpm eslint --fix`
- **Formatting (Prettier):** `pnpm prettier --write <files>`
- **Locale normalization (i18n-tasks):** `bundle exec i18n-tasks normalize` (required whenever `config/locales/*.yml` files are modified)
- **Security scanning:** `bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error` and `bin/bundler-audit check` (part of CI; run when touching authorization, input handling, or dependencies). `bin/bundler-audit` auto-refreshes the local advisory DB itself (at most once per hour, tracked in a gitignored `tmp/bundler-audit-last-checked-at` marker) — don't pass `--update` manually.

### Devenv Tasks (Agent-Friendly Shortcuts)

`devenv.nix` defines `tasks` that wrap common workflows with dependent-service readiness checks (Postgres, Sapporo/WES, vnu) and, where safe, skip redundant work via `execIfModified`. Run any of them with `devenv tasks run <name>`; see the full dependency graph with `devenv tasks list`.

- **`app` process** (not a task) — `devenv processes start app` / `devenv processes stop app` run this checkout's `bin/dev` (web, CSS, JS, GoodJob worker) after Postgres and Sapporo are ready and `rails:db:prepare` has run; stopping it shuts down all of `bin/dev`'s children. It's disabled by default, so `devenv up` doesn't start it. Prefer it over a bare `bin/dev`.
- **`rails:db:prepare`** — `bin/rails db:prepare`, skipped if nothing under `db/migrate/`, `db/structure.sql`, or `db/seeds.rb` changed since the last successful run.
- **`rails:db:test:reset`** — `bin/rails db:test:prepare`: drops/recreates the test database and reloads the schema. Does **not** run `db:seed` (Minitest tests use `test/fixtures/`, not seed data).
- **`worktree:prune`** — `bin/worktree prune --yes` once Postgres is ready: drops shared databases left behind by linked worktrees removed without `bin/worktree remove` (see "Git Worktrees" above).
- **`rails:test:targeted`** — `bin/rails test`, skipped if nothing under `app/`, `test/`, `db/migrate/`, `config/`, or `Gemfile.lock` changed since the last successful run; waits for Postgres, Sapporo, and vnu, since controller/component tests call `w3c_validate` and the Sapporo integration test needs WES.
- **`repo:preflight`** — no-side-effect check that Postgres, Sapporo, vnu, Rails, and pnpm are all healthy; run this first when debugging an unfamiliar or possibly broken environment instead of guessing from error output.
- **`repo:lint`** — runs the full lint/format suite from lefthook.yml (RuboCop, Herb, ESLint, Prettier scoped to files changed vs. HEAD, i18n-tasks normalize) as one command.
- **`ci:fast`** — reduced local CI subset (RuboCop + `bin/rails test`) for fast iterative feedback; see `bin/ci` for a broader local subset and "CI parity" above for what only `ci.yml` runs.

---

## Architecture & Coding Conventions

### UI & ViewComponents

- **Prefer `Pathogen::*` components:** When building or updating reusable UI, use components from the `pathogen_view_components` gem (source: `bundle show pathogen_view_components`). App-specific components live in `app/components/`.
- **Do not add new `Viral::*` components:** `Viral::*` components are legacy debt. Replace existing `Viral::*` call sites with `Pathogen::*` equivalents when touching those views rather than extending `Viral`.
- **Use semantic, accessible HTML in ERB templates** (see [view-helpers.instructions.md](.github/instructions/view-helpers.instructions.md)).
- **Preview/document components with Lookbook** (development only) rather than ad hoc test pages.

### Authorization

- Use `action_policy` (`app/policies/`), not Pundit/CanCanCan patterns. Policies inherit from `ApplicationPolicy < ActionPolicy::Base`. GraphQL authorization goes through `action_policy-graphql`.

### Internationalization (i18n)

- Never hardcode user-facing strings in controllers, models, components, or `.erb` views.
- Add translation keys to `config/locales/en.yml` (and corresponding locale files if applicable) and run `bundle exec i18n-tasks normalize`.

### JavaScript & Assets

- Use `pnpm` exclusively for Node package management (`pnpm-lock.yaml` is the source of truth).
- Runtime JavaScript is bundled via **esbuild** (`esbuild.config.mjs`) — this project does not use Rails Import Maps.
- Write unit tests for Stimulus controllers and JS utilities in Vitest, following [docs/testing/javascript.md](docs/testing/javascript.md).

### Feature Flags

- Flags are defined in `config/features.yml` and managed via Flipper. Check an existing flag's `admin_manageable`/`enable_in_development` conventions before adding a new one.

### Data Integrity

- Soft deletion uses `paranoia` — destroying a record marks it deleted rather than removing the row; respect existing scopes (`with_deleted`, `only_deleted`) rather than querying around them.
- Audit history uses `logidze` (`has_logidze`) on select models — do not bypass it with raw SQL writes to audited columns without considering the audit trail.

## Specialized Instruction Files

This application uses specialized instruction files to define best practices for specific areas:

- Rails 8: `.github/instructions/rails8.instructions.md` for Rails 8 conventions
- Turbo/Stimulus: `.github/instructions/turbo-stimulus.instructions.md` for Hotwire patterns
- TailwindCSS: `.github/instructions/tailwind.instructions.md` for styling guidelines
- esbuild/JavaScript assets: `.github/instructions/esbuild.instructions.md` for JS bundling conventions
- View helpers: `.github/instructions/view-helpers.instructions.md` for Action View helper conventions

---

## Search Scope (All Agents)

Every agent and subagent working in this repository — including custom subagents defined under `.github/agents/` — must follow these rules:

- Confine file, symbol, and content searches to this repository's working directory. Never search, glob, or grep from the filesystem root or outside the repository — this includes probing system-wide gem/package install directories (e.g. `/nix/store`, `/usr/lib/ruby`, global `node_modules`) looking for dependency source.
- If you need to inspect a dependency's source (e.g. a gem or npm package), resolve its exact path inside the project environment first (this requires dependencies to already be installed via `bin/setup`, see "Essential Commands" above), then read only within that resolved path:
  - Ruby gems: `bundle show <gem_name>`
  - Node packages: `pnpm list <package_name> --parseable` (prints the resolved path on disk; plain `pnpm list <package_name>` only prints the version tree, e.g. `└── @hotwired/stimulus@3.2.2`) or inspect `node_modules/<package_name>` directly
- Never run bare `gem`/`npm`/`find` commands against the whole filesystem to locate dependency source, and never fall back to a filesystem-wide search because a repository-scoped search didn't find what you needed — resolve the path via devenv as above instead.

---

## Boundaries & Restrictions

- **Do not modify Nix lockfiles** (`devenv.lock`, `flake.lock`) unless explicitly asked to upgrade environment dependencies.
- **Do not commit secrets** or local `.env` overrides.
- **Do not alter `db/structure.sql` manually** (the app uses `config.active_record.schema_format = :sql`, so there is no `db/schema.rb`); always generate migrations via `bin/rails generate migration ...` and run `bin/rails db:migrate`.

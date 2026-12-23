---
name: ci-and-testing
description: Run IRIDA Next tests, linters, formatters, security scanners, and local CI checks. Use when running or choosing Rails/system/JS tests, RuboCop/Herb/ESLint/Prettier/i18n-tasks, Brakeman/bundler-audit/pnpm audit, devenv tasks, or reproducing a `.github/workflows/ci.yml` failure locally.
tools: bash, rg, glob, view
---

# CI, Testing & Linting (IRIDA Next)

Run the smallest command that covers your change. Commands already run from the repo/worktree root with devenv loaded by the `preToolUse` hook — don't `cd` to the root or source `devenv-agent-env.sh` yourself.

## Testing

- Rails unit/integration: `bin/rails test`; single file: `bin/rails test test/models/sample_test.rb`
- Rails system tests (Capybara + Playwright): `bin/rails test:system` (`HEADLESS=false` to watch the browser)
- JavaScript (Vitest + Testing Library): `pnpm test:js` for fast feedback; `pnpm test:js:coverage` is required before opening a PR (CI enforces per-file coverage thresholds). Conventions (lifecycle, mocking, coverage): [docs/testing/javascript.md](../../../docs/testing/javascript.md).
- Fixtures: Minitest with `test/fixtures` (no factories). The most-used users, groups, projects, samples and workflow-execution states are in the [fixture cheat-sheet](fixtures.md).

## CI parity

[.github/workflows/ci.yml](../../workflows/ci.yml) is the authoritative CI definition. `bin/ci` (see `config/ci.rb`) is only a local subset: setup, RuboCop, Bundler Audit, Brakeman, `bin/rails test`, `bin/rails test:system`, and a seed replant check (local-only; `ci.yml` doesn't run it). Run the relevant subset, not the whole script.

`bin/ci` does **not** cover these `ci.yml` checks; run them when relevant:

- JS unit tests with coverage thresholds (JS changed): `pnpm test:js:coverage`
- Herb ERB lint/format check (CI checks only changed `.erb` files): `pnpm run herb:lint <files>` and `pnpm run herb:format:check <files>`
- JS dependency audit (JS dependencies changed): `pnpm audit --prod --audit-level critical`
- Sapporo/WES integration test (needs the `sapporo` devenv process; skips itself otherwise): `bin/rails test test/integration/sapporo/integration_sapporo_test.rb`

CI's unit/integration job sets `DEFAULT_TEST_EXCLUDE='test/{system,integration/sapporo,dummy,fixtures}/**/*_test.rb'`, so the Sapporo test runs only in its own job. A plain local `bin/rails test` uses Rails' default exclude (`test/{system,dummy,fixtures}/**/*_test.rb`) and also runs the Sapporo test; set that variable to mirror CI exactly.

## Linting & Formatting (matches `lefthook.yml`)

Run on modified files before finishing a task:

- Ruby: `bundle exec rubocop -A`
- ERB (Herb): `pnpm run herb:format <files>` and `pnpm run herb:lint <files>` — the `@herb-tools/*` npm packages CI and lefthook use. Don't use `bundle exec herb` (a transitive `reactionview` gem whose version can differ).
- JavaScript: `pnpm eslint --fix`
- Formatting: `pnpm prettier --write <files>`
- Locales: `bundle exec i18n-tasks normalize` (required whenever `config/locales/*.yml` changes)
- Security (part of CI; run when touching authorization, input handling, or dependencies): `bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error` and `bin/bundler-audit check`. `bin/bundler-audit` refreshes its advisory DB itself (at most hourly, via gitignored `tmp/bundler-audit-last-checked-at`) — don't pass `--update`.

## Devenv tasks

`devenv.nix` tasks wrap workflows with service-readiness checks (Postgres, Sapporo/WES, vnu) and, where safe, skip redundant work via `execIfModified`. Run with `devenv tasks run <name>`; list the graph with `devenv tasks list`.

- `app` process (not a task) — `devenv processes start app` / `devenv processes stop app` run this checkout's `bin/dev` (web, CSS, JS, GoodJob worker) after Postgres and Sapporo are ready and `rails:db:prepare` has run; stopping it stops all of `bin/dev`'s children. Disabled by default, so `devenv up` doesn't start it. Prefer over bare `bin/dev`.
- `rails:db:prepare` — `bin/rails db:prepare`; skipped unless `db/migrate/`, `db/structure.sql`, or `db/seeds.rb` changed since the last success.
- `rails:db:test:reset` — `bin/rails db:test:prepare` (drops/recreates the test DB, reloads schema). Does **not** seed; tests use `test/fixtures/`.
- Databases are per worktree: in a linked worktree, `DB_SUFFIX` (from `bin/worktree`) is appended to every development/test database name on the shared Postgres, and parallel test workers use `_<n>` copies of those. `db:prepare`, test resets and test runs only touch this worktree's databases; never drop or reset another suffix's. Services must be running in the main checkout (first entry of `git worktree list`).
- `rails:test:targeted` — `bin/rails test`; skipped unless `app/`, `test/`, `db/migrate/`, `config/`, or `Gemfile.lock` changed since the last success. Waits for Postgres, Sapporo, and vnu (controller/component tests call `w3c_validate`; the Sapporo test needs WES).
- `repo:preflight` — side-effect-free health check of Postgres, Sapporo, vnu, Rails, and pnpm. Run it first when the environment seems broken instead of guessing from errors.
- `repo:lint` — the full lefthook lint/format suite (RuboCop, Herb, ESLint, Prettier scoped to files changed vs. HEAD, i18n-tasks normalize) as one command.
- `ci:fast` — RuboCop + `bin/rails test` for fast iterative feedback. Use `bin/ci` for a broader subset and "CI parity" above for what only `ci.yml` runs.

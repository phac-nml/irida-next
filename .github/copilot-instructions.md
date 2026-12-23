# IRIDA Next — Copilot Instructions

[`AGENTS.md`](../AGENTS.md) is the single source of truth for this repository's agent guidance (environment, commands, conventions, boundaries), with area-specific rules in [`.github/instructions/`](instructions/) and on-demand detail in [`.github/skills/`](skills/) (e.g. [`ci-and-testing`](skills/ci-and-testing/SKILL.md), [`devenv-environment`](skills/devenv-environment/SKILL.md)). Read it before making or reviewing changes.

This file exists only for Copilot surfaces that read `.github/copilot-instructions.md` but not `AGENTS.md` (e.g. Copilot Chat on github.com, and code review started from an IDE). Keep it a short summary; put new guidance in `AGENTS.md`.

## Essentials

- Rails 8.1 majestic monolith (Ruby 3.4, PostgreSQL 18). Fat models, skinny controllers: domain logic goes in models/concerns. `app/services/` is legacy debt: don't add services; when reworking one, move its logic to the model/concern and keep its `authorize!` checks in the controller or GraphQL mutation. Only Nextflow/GA4GH WES orchestration stays a service.
- Hotwire-first (Turbo + Stimulus), Tailwind CSS v4, JavaScript bundled with esbuild (no Import Maps), `pnpm` only.
- UI uses ViewComponent; prefer `Pathogen::*` components and don't add new legacy `Viral::*` ones.
- Authorization uses `action_policy` (`app/policies/`, and `action_policy-graphql` for GraphQL), not Pundit/CanCanCan.
- Never hardcode user-facing strings; add i18n keys under `config/locales/`.
- Respect `paranoia` soft deletion and `logidze` audit history; don't bypass them.
- Schema changes go through migrations; never edit `db/structure.sql` by hand (`schema_format = :sql`).
- Tests use Minitest with `test/fixtures`, not factories; keep `mocha` to narrow interaction tests. Before finishing, lint changed files (`devenv tasks run repo:lint`) and run the smallest relevant tests (e.g. `bin/rails test <file>`).
- Jobs in `app/jobs` must be idempotent via `ActiveJob::Continuable` steps/cursors, with tests covering each idempotency edge case (interrupt/resume per step, re-run, retry).
- Feature flags are Flipper, defined in `config/features.yml`.
- The default branch is `main`. Rebase and force-push a PR branch only if you alone work on it (or its authors agree); otherwise merge `main` into it. Before a force-push, record the upstream head, confirm it has no remote-only commits, and pin the lease to it (`--force-with-lease=<branch>:<sha>`).
- Never resolve or delete PR review comments; the commenter does that. Reply to each with the commit hash that addressed it.

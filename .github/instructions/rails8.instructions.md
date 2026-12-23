---
applyTo: "app/**/*.rb,config/**/*.rb,lib/**/*.rb,lib/**/*.rake,db/**/*.rb,test/**/*.rb"
---

# Rails 8 Coding Standards

## Framework

- GoodJob for background jobs; Minitest for tests; PostgreSQL everywhere; follow Rails naming/file conventions.
- Style is `rubocop-rails-omakase` (`.rubocop.yml`): double-quoted strings, spaced array brackets (`[ a, b ]`); autocorrect with `bundle exec rubocop -A`.

## Controllers

- Thin, HTTP-only: strong parameters for all input, `before_action` for auth/shared setup.
- Form submissions usually respond with `format.turbo_stream`: `:ok` on success, `status: :unprocessable_content` on failure, with messages rendered via the `shared/flash` partial (`type: "success"`/`"alert"`). Use `redirect_to` with `flash[:success]`/`flash[:error]` (not notice/alert) when navigating away.

## Models

- Validate extensively (custom validators when built-ins don't suffice); scopes for reusable queries returning relations; associations with explicit `dependent:` options.
- Keep callbacks minimal. Domain logic goes on the model or in `app/models/concerns`, not a service.

## Service Objects (`app/services`) — legacy

- Don't add services or `Base*Service` subclasses; only external-system orchestration (Nextflow/GA4GH WES) stays a service. When substantially changing a service, move its logic to the model/concern and leave a thin delegator, or delete it if it has no callers.
- `BaseService` runs `authorize!` and `update_progress_bar` inside the service: when migrating, move every `authorize!` to the controller or GraphQL mutation (never drop one) and progress broadcasting to a concern or job.
- No speculative abstractions (base classes, strategies, interfaces) for one use case; duplicate across two call sites before abstracting on the third.

## Views

- ViewComponents (`app/components/`, `Pathogen::*` first) for reusable UI; partials only for simple page-local fragments; keep logic in components or helpers; `content_for` for layout regions; Turbo conventions for dynamic updates.

## Jobs

- Inherit from `ApplicationJob`; keep jobs idempotent; explicit `retry_on`/`discard_on` for expected failures; enqueue with `perform_later`.

## Testing

- Minitest with `test/fixtures`; never add FactoryBot or other factory libraries.
- Exercise real objects by default; reserve `mocha` for narrow interaction tests (e.g. asserting an external call), not as a substitute for fixtures.
- Prefer fast unit/integration tests over system tests unless a real browser is required.

JavaScript bundling rules (esbuild, not Import Maps; `pnpm`) are in `AGENTS.md` and `esbuild.instructions.md`.

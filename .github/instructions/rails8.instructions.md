---
applyTo: "app/**/*.rb,config/**/*.rb,lib/**/*.rb,lib/**/*.rake,db/**/*.rb,test/**/*.rb"
---

# Rails 8 Coding Standards

## Framework

- GoodJob for background jobs; Minitest for tests; PostgreSQL everywhere; follow Rails naming/file conventions; use the ActiveModel attributes API.
- Style is `rubocop-rails-omakase` (`.rubocop.yml`): double-quoted strings, spaced array brackets (`[ a, b ]`); autocorrect with `bundle exec rubocop -A`.

## Controllers

- Thin, HTTP-only: strong parameters for all input, `before_action` for auth/shared setup, `redirect_to` with notice/alert after form submissions, respond to HTML/Turbo Stream/JSON as appropriate.

## Models

- Validate extensively (custom validators when built-ins don't suffice); scopes for reusable queries returning relations; associations with explicit `dependent:` options.
- Keep callbacks minimal. Single-model domain logic goes on the model or in `app/models/concerns`, not a service.

## Service Objects (`app/services`)

- Only for genuine orchestration: multiple models in a transaction, or external systems (e.g. Nextflow/WES workflow submission). Never a default landing spot for code that doesn't fit a controller.
- No speculative abstractions (base classes, strategies, interfaces) for one use case; duplicate across two call sites before abstracting on the third.

## Views

- Partials/components for reuse; keep logic in helpers or view objects; `content_for` for layout regions; Turbo conventions for dynamic updates.

## Jobs

- Inherit from `ApplicationJob`; keep jobs idempotent; purpose-based queue names; explicit retry behavior; enqueue with `perform_later`.

## Testing

- Minitest with `test/fixtures`; never add FactoryBot or other factory libraries.
- Exercise real objects by default; reserve `mocha` for narrow interaction tests (e.g. asserting an external call), not as a substitute for fixtures.
- Prefer fast unit/integration tests over system tests unless a real browser is required.

JavaScript bundling rules (esbuild, not Import Maps; `pnpm`) are in `AGENTS.md` and `esbuild.instructions.md`.

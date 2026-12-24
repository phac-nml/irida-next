---
applyTo: "**/*.rb"
---
# Rails 8 Coding Standards

## Framework Best Practices
- Use GoodJob for background job processing
- Follow Rails conventions for naming and file organization
- Use ActiveModel attributes API for defining model attributes
- Use Rails built-in testing tools (Minitest) for all test cases
- Use PostgreSQL for development and production environments
- Style is enforced by RuboCop's `rubocop-rails-omakase` config (`.rubocop.yml`): prefer double-quoted strings and spaced array literal brackets (`[ a, b ]`); run `bundle exec rubocop -A` to autocorrect

## Rails Controllers
- Keep controllers thin, focused on HTTP concerns
- Use strong parameters for all user input
- Prefer redirect_to with notice/alert over render for form submissions
- Use before_action filters for authentication and shared setup
- Respond to appropriate formats (HTML, Turbo Stream, JSON)

## Rails Models
- Use Rails validations extensively to ensure data integrity
- Add custom validation methods when built-in validators aren't sufficient
- Keep model callbacks minimal; prefer `app/models/concerns` over service objects for domain logic that belongs to a single model
- Use scopes for common queries that return ActiveRecord::Relation
- Implement proper associations with dependent options

## Service Objects (`app/services`)
- Favor fat models/concerns first: if logic operates on a single model's own state, it belongs on the model or in a concern, not a service
- Reach for a service object only for genuine orchestration — operations spanning multiple models in a transaction, or coordination with an external system (e.g. submitting a workflow run to Nextflow/WES)
- Don't create a service object as a default landing spot for anything that doesn't fit cleanly in a controller action
- Avoid speculative abstractions (new base classes, strategy objects, interfaces) for a single use case; duplicate small amounts of logic across two call sites before abstracting on a third

## Rails Views
- Use partials for reusable components
- Keep logic out of views, use helpers or view objects when needed
- Follow Turbo conventions for dynamic page updates
- Use content_for to define regions of content in layouts
- Use Rails helpers appropriately (form_with, link_to, etc.)

## JavaScript Bundling
- This project bundles JavaScript with esbuild (`esbuild.config.mjs`), not Rails Import Maps — there is no `config/importmap.rb`
- Add new entry points in `esbuild.config.mjs`'s `entryPoints` map
- Import JavaScript modules using ESM imports
- Manage dependencies with `pnpm`; keep `pnpm-lock.yaml` committed and in sync with `package.json`
- Organize JavaScript code in modular files under `app/javascript`

## ActiveJob and GoodJob
- Create dedicated job classes that inherit from ApplicationJob
- Jobs under `app/jobs` must be idempotent using `ActiveJob::Continuable`, and their tests must cover every idempotency edge case; see `.github/instructions/active-job.instructions.md`
- Use meaningful queue names based on purpose
- Set appropriate retry behavior for each job
- Use perform_later for background processing

## Testing Conventions
- Use Minitest with `test/fixtures` for test data; do not introduce FactoryBot or other factory libraries
- Exercise real objects and collaborators rather than stubbing them by default
- Reserve `mocha` for narrow interaction tests (e.g. asserting an external call happened), not as a substitute for fixtures or real object behavior
- Favor fast, focused unit/integration tests over broad system tests when the behavior doesn't require a real browser

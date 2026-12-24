---
applyTo: "app/**/*.rb,config/**/*.rb,lib/**/*.rb,lib/**/*.rake,db/**/*.rb,test/**/*.rb"
---

# Rails 8 Coding Standards

## Framework

- Style is `rubocop-rails-omakase` (`.rubocop.yml`): double-quoted strings, spaced array brackets (`[ a, b ]`); autocorrect with `bundle exec rubocop -A`.
- Jobs inherit from `ApplicationJob` (GoodJob backend).
- `app/services/` is legacy — see AGENTS.md "Code Philosophy"; migrating auth: authorization skill `migrating-service-auth.md`.

## Controllers

- Thin, HTTP-only: strong parameters for all input, `before_action` for auth/shared setup.
- Form submissions usually respond with `format.turbo_stream`: `:ok` on success, `status: :unprocessable_content` on failure, with messages rendered via the `shared/flash` partial (`type: "success"`/`"alert"`). Use `redirect_to` with `flash[:success]`/`flash[:error]` (not notice/alert) when navigating away.

## Views

- ViewComponents (`app/components/`, `Pathogen::*` first) for reusable UI; partials only for simple page-local fragments.

## Testing

- Prefer fast unit/integration tests over system tests unless a real browser is required.

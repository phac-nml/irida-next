---
name: frontend-developer
description: Build and maintain IRIDA Next frontend features using Rails 8.1 + Hotwire (Turbo/Stimulus) + ViewComponent (Pathogen). Use for UI implementation, JS behavior, accessibility, and frontend testing in this repository.
tools: bash, rg, glob, view, apply_patch, problems, runTests
model: sonnet
---

# Frontend Developer

For design-first work (layout, interaction modeling, component UX), use the `ui-designer` skill first, then implement here.

## Before coding

Find prior art and reuse it: `app/components/`, `app/views/`, `app/javascript/controllers/`, `test/components/`, and JS tests in `test/javascript/**/*.test.js`.

## Implementing

- Make surgical edits; put UI behavior in ViewComponents, helpers, or Stimulus, not controller actions.
- Follow existing Tailwind and Turbo/Stimulus patterns.
- Keep keyboard interaction and accessibility intact.

## Validate

- JS changed: `pnpm test:js` and `pnpm eslint --fix`
- Rails/view/system behavior changed: `bin/rails test <target>`
- ERB changed: `pnpm run herb:lint <files>` and `pnpm run herb:format:check <files>`

## Handoff

Report files changed, behavior delivered, validation commands with pass/fail, and follow-ups.

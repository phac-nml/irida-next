---
name: feature-recipe
description: End-to-end checklist for adding or changing an IRIDA Next feature the house way (route → controller → policy → model/concern → Turbo Stream → Pathogen component → i18n → tests → GraphQL → Flipper). Use when implementing a new user-facing feature, endpoint, or action, or when planning one.
tools: bash, rg, glob, view
---

# Feature Recipe (IRIDA Next)

Work through the steps that apply; skip the rest. Domain background: [domain-model](../domain-model/SKILL.md); file locations: [code-map](../domain-model/code-map.md). Commands, CI and linting: [ci-and-testing](../ci-and-testing/SKILL.md).

1. **Route** — add it to the matching `config/routes/*.rb` file, not `config/routes.rb`: `project.rb` (scoped `*namespace_id/:project_id`, `module: :projects`), `group.rb` (`-/groups/*group_id/-/…`), `profile.rb`, `dashboard.rb`, `user.rb`, `api.rb`, `workflow_executions.rb` (drawn only when pipelines exist). Follow the neighbouring resource style.
2. **Controller** — thin: strong params, `before_action` setup, `authorize! <record>, to: :<rule>?` (or `authorized_scope` for lists), then one model call and render. Reuse a shared concern in `app/controllers/concerns/` when the action exists for both groups and projects.
3. **Policy rule** — add `<action>?` to the record's policy in `app/policies/`, based on `effective_access_level` and `Member::AccessLevel` constants (e.g. `Member::AccessLevel.manageable.include?(effective_access_level)`). Never leave the check to the model. Patterns, scopes and tests: [authorization](../authorization/SKILL.md).
4. **Domain logic** — a model method or a concern in `app/models/concerns/`, **not** a new service (`app/services/` is legacy; see `AGENTS.md`). Use the namespace traversal helpers for hierarchy queries, keep `paranoia`/`logidze` behaviour, and record activity with `create_activity` where similar actions do. Long-running work goes in a job (`app/jobs/`). Use an `app/forms/` object only to validate multi-field UI input. Files, jobs, auth, config and migrations must stay deployment-neutral and safe across instances: see [deployment-and-auth](../deployment-and-auth/SKILL.md).
5. **Response** — Turbo Stream first: `respond_to { |format| format.turbo_stream { … } }` with an `<action>.turbo_stream.erb` view. Render `status: :unprocessable_content` on failure, and render messages through the `shared/flash` partial (`type: "success"` / `"alert"`). Use `redirect_to` with `flash[:success]`/`flash[:error]` only when navigating away.
6. **UI** — `Pathogen::*` components first (source: `bundle show pathogen_view_components`), then app components in `app/components/`; never add `Viral::*`. Make it accessible and add `dark:` variants. Add a Lookbook preview in `test/components/previews/` for new components.
7. **i18n** — every user-facing string goes in locale files under `config/locales/` (`en.yml`/`fr.yml`, or `components.*.yml` for components), in both English and French. Then run `bundle exec i18n-tasks normalize`; `test/i18n_test.rb` fails on missing or unused keys.
8. **Tests** (Minitest + fixtures; see the fixture cheat-sheet in [ci-and-testing](../ci-and-testing/fixtures.md)):
   - model/concern: `test/models/`
   - policy rule: `test/policies/` (`Policy.new(record, user:).apply(:rule?)`), including a user without access
   - controller/integration: `test/controllers/` (`sign_in users(:john_doe)`, `format: :turbo_stream`), including the unauthorized path
   - component: `test/components/` (`ViewComponentTestCase`)
   - system: `test/system/` only when the behaviour needs a real browser
   - GraphQL: `test/graphql/`
9. **GraphQL** (only if exposed) — type in `app/graphql/types/`, mutation in `app/graphql/mutations/` (inherit `BaseMutation`; check `GraphqlPolicy#mutate?` like the existing mutations, plus the record-level `authorize!`), resolver in `app/graphql/resolvers/`. Regenerate the contract with `bin/rails graphql:dump_schema` and commit `app/graphql/schema.graphql`.
10. **Feature flag** (if gated) — add the flag to `config/features.yml` with `name`/`description` in `en` and `fr`, plus `admin_manageable` / `enable_in_development` like its neighbours; check it with `Flipper.enabled?(:flag)`. Every flag is **on** in tests, so cover the disabled path with `Flipper.disable(:flag)`.
11. **Finish** — lint changed files (`devenv tasks run repo:lint`) and run the smallest relevant tests. For manual or browser verification, start the app per [dev-server](../dev-server/SKILL.md).

---
name: authorization
description: Enforce access control in IRIDA Next with action_policy. Use when adding or changing a policy rule or scope in `app/policies/`, calling `authorize!` / `authorized_scope` / `allowed_to?`, adding GraphQL types, resolvers or mutations, testing access, or moving `authorize!` calls out of `app/services/`.
tools: rg, glob, view
---

# Authorization (IRIDA Next)

Who has which access level (memberships, inheritance, group links, bots) is in [domain-model/namespaces-and-access.md](../domain-model/namespaces-and-access.md). This skill covers **enforcing** it with `action_policy`.

## Must-follow rules

- Authorize in the controller or GraphQL layer: `authorize! record, to: :rule?` for one record, `authorized_scope(Model, type: :relation[, as: :named_scope])` for lists. Nothing forces this (there's no `verify_authorized`), so every new action needs its own check. Never rely on a model or a view to hide data.
- Rules compute access from `effective_access_level` and `Member::AccessLevel` constants, never a direct `Member` lookup on one namespace.
- Set `details[:name]` before returning `false` when the rule's i18n message uses `%{name}`, and add messages under `action_policy.policy.*` in `config/locales/action_policy.{en,fr}.yml`.
- Archived projects are read-only via `pre_check :check_project_archived` in four policies: `ProjectPolicy` and `Namespaces::ProjectNamespacePolicy` deny every rule except their own read-only `except:` lists (add a new read-only rule to the list of the policy that defines it); `SamplePolicy` (`only: %i[destroy_attachment?]`) and `WorkflowExecutionPolicy` (`only: %i[create?]`) deny only the listed rules (add a new write rule there).
- When moving logic out of a service, every `authorize!` in it must move to the caller (controller and GraphQL mutation), and every `authorized_scope` filter must still narrow the records acted on; never drop one. Keep job-time checks by default ([migrating-service-auth.md](migrating-service-auth.md)).
- Test the denied path as well as the allowed one.

## Reference files

- [policies.md](policies.md) — read when writing or changing a policy rule, `scope_for` scope, token rule, or `allowed_to?` ability.
- [graphql.md](graphql.md) — read when adding a GraphQL type, resolver, field or mutation.
- [migrating-service-auth.md](migrating-service-auth.md) — read when moving logic out of `app/services/`.
- [testing.md](testing.md) — read when writing policy, controller or GraphQL access tests.

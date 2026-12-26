# Policies

Part of the [authorization skill](SKILL.md).

## Structure

- Policies live in `app/policies/` and inherit `ApplicationPolicy < ActionPolicy::Base`, which adds an optional `token` context next to `user`. Namespace policies share `NamespacePolicy`; `ProjectPolicy < NamespacePolicy`; `Namespaces::ProjectNamespacePolicy` / `UserNamespacePolicy` live in `app/policies/namespaces/`.
- Each record policy has a memoized `effective_access_level`, built on `Member.effective_access_level(namespace, user)`. Examples: `ProjectPolicy` gives `OWNER` when the parent is the user's own namespace; `SamplePolicy` uses `record.project.namespace`.
- Rules return `true`/`false`. Typical checks:
  - `effective_access_level > Member::AccessLevel::NO_ACCESS`
  - `Member::AccessLevel.manageable.include?(effective_access_level)`
  - `effective_access_level == Member::AccessLevel::OWNER`
- Before returning `false`, set `details[:name] = record.name` so the `%{name}` in the i18n message (`config/locales/action_policy.{en,fr}.yml`, keyed `action_policy.policy.<policy>.<rule>?`) is filled in. Controllers render that message through `rescue_from ActionPolicy::Unauthorized` in `ApplicationController` (status `:unauthorized`, `shared/error/not_authorized`).

## Special cases

- **Archived projects:** `pre_check :check_project_archived` (`deny!` if the project namespace is archived) is declared in four policies:
  - `ProjectPolicy` and `Namespaces::ProjectNamespacePolicy` (most member, bot, automated workflow and metadata template rules) apply it to every rule except their own `except:` list of read-only rules. A new rule that must work on archived projects goes in the `except:` list of the policy that defines it.
  - `SamplePolicy` (`only: %i[destroy_attachment?]`) and `WorkflowExecutionPolicy` (`only: %i[create?]`, project namespaces only) apply it only to the listed rules. A new write rule there must be added to `only:`, or it will work on archived projects.
- **UPLOADER and tokens:** `UPLOADER` users (typically bots) are excluded from UI read rules such as `read_sample?` and `activity?` (`effective_access_level != UPLOADER`). They pass selected rules only through `token_active?(effective_access_level)`, i.e. an active `Current.token`. Keep that distinction when adding rules a bot uploader needs over the API.
- **`global_groups`:** a public namespace gives `GUEST` when the flag is on; this already happens inside `effective_access_level`.

## Scopes

- `scope_for :relation[, :name] do |relation, **options| … end` builds the list of records a user may see. Use one via `authorized_scope(Model, type: :relation, as: :name, scope_options: { … })`.
- Existing named scopes: `automated`, `automated_and_shared`, `group_projects`, `group_shared`, `manageable`, `manageable_without_shared_links`, `namespace_attachments`, `namespace_samples`, `personal`, `project_samples_transferable`, `public_groups`, `user`, plus each policy's default `scope_for :relation`. Reuse one before adding a new one.
- Scopes compose: `ProjectPolicy`'s default scope builds on `authorized_scope(Namespace, type: :relation, scope_options: { access_level:, include_project_namespaces:, include_shared_links: … })`. Use the traversal helpers for hierarchy, never recursive SQL.

## Abilities for views

Controllers build ability hashes for views and components, e.g. `@allowed_to = { create_bot_accounts: allowed_to?(:create_bot_accounts?, @namespace), … }`; layouts also call `allowed_to?` directly. Hiding a button is not authorization: the action behind it still needs `authorize!`.

# Namespaces and access

Part of the [domain-model skill](SKILL.md). A map, not a spec: confirm details in the files named here.

## Namespaces, groups, projects

- `Namespace` (`app/models/namespace.rb`) is an STI base (`has_logidze`, `acts_as_paranoid`, `HasPuid`, `Routable`). Subclasses and `sti_name`s: `Group` ("Group", PUID prefix `GRP`), `Namespaces::ProjectNamespace` ("Project", `PRJ`), `Namespaces::UserNamespace` ("User", `USR`).
- `parent_id` builds the tree, at most `Namespace::MAX_ANCESTORS` (10) deep. Project namespaces need a parent and can't be parents; user namespaces have no parent and can parent projects but not groups. `children` returns only subgroups; a group's projects are `project_namespaces`.
- `Project` (`app/models/project.rb`; paranoid, no logidze) `belongs_to :namespace` (a `Namespaces::ProjectNamespace`) and delegates `name`, `path`, `full_path`, `puid`, `parent`, `metadata_summary`, etc. to it. Members, bots, group links, attachments and automated workflows hang off the project namespace; samples belong to `Project`.
- `Routable` (`app/models/concerns/routable.rb`) gives each namespace a `Route` (`app/models/route.rb`, polymorphic `source`) storing `path` (e.g. `group-1/subgroup-1`) and `name`. Use `full_path` / `full_name` and `Routable.find_by_full_path`.
- Hierarchy queries: use `Namespaces::Traversal::RouteBased` (`app/models/namespaces/traversal/`). Instance methods: `ancestors`, `self_and_ancestors`, `self_and_ancestors_of_type(types)`, `descendants`, `self_and_descendants`, `self_and_descendants_of_type(types)`, `*_ids`. Relation scopes: `Namespace.where(id:).self_and_descendants`, `.without_descendants`, `.as_ids`. They match route path prefixes; don't write recursive SQL.
- `metadata_summary` (jsonb, field → sample count) and `samples_count` roll up the ancestor chain via `Namespaces::ProjectNamespace#update_metadata_summary_by_*` and `Namespace.transfer_samples_count_delta`.

## Access

- `Member` (`app/models/member.rb`): `user` + `namespace` (Group or Project namespace) + `access_level` + optional `expires_at`. `Member::AccessLevel`: `NO_ACCESS` 0, `GUEST` 10, `UPLOADER` 20 (API uploader), `ANALYST` 30, `MAINTAINER` 40, `OWNER` 50; `AccessLevel.manageable` = maintainer + owner.
- `Member.effective_access_level(namespace, user)` is the source of truth: `OWNER` if the user owns the parent user namespace; else the highest unexpired membership on the namespace **or any ancestor** (access inherits down); else — only when there is no such membership, even a lower one — the best group link; else `GUEST` if the `global_groups` flag is on and the namespace is `public?`; else `NO_ACCESS`.
- Membership rules: a descendant membership can't be lower than the user's ancestor-group level (`higher_access_level_than_group`); the last owner can't be removed; `UpdateMembershipsJob` raises descendant memberships after a group transfer.
- `NamespaceGroupLink` gives a `group` access to a `namespace` (another group or a project namespace; unique per pair, never the group itself): the namespace is shared **with** the group, at `group_access_level`, optionally expiring. Unexpired links on the namespace **or its ancestors** apply, so access inherits down. A user who is a member of the linked group or one of its ancestors gets `LEAST(link level, their level there)`, taking the best across links. In the UI this is "sharing" (`ShareActions`); `Group#shared_namespaces` lists what a group has been given access to, and `shared_with_groups` lists the groups a namespace is shared with.
- Bots: `User.user_type` (`HasUserType`) is `human`, `project_bot`, `group_bot`, or `project_automation_bot`. `NamespaceBot` ties a bot user to a namespace (its `membership` is a normal `Member`). Each project namespace has an `automation_bot` that submits automated workflow runs.
- `PersonalAccessToken`: digest-stored token (raw `token` readable only right after create); `scopes` from `Irida::Auth` (`api`, `read_api`); `active` = not revoked or expired; `revoke!`.
- Sign-in (local Devise accounts and OmniAuth providers) and how users are created from provider data: [deployment-and-auth/omniauth.md](../deployment-and-auth/omniauth.md).
- Policies: `app/policies/` (`ApplicationPolicy < ActionPolicy::Base`, `authorize :token, optional: true`). Rules compute `Member.effective_access_level`; list scoping uses `scope_for :relation`. GraphQL mutations only check `GraphqlPolicy#mutate?` (session user, or active token with `api` scope); record-level checks currently run inside the services they call.

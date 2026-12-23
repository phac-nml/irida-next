---
name: domain-model
description: Index of IRIDA Next domain references. Use when changing or reasoning about access levels and sharing (group links), namespace hierarchy queries, sample metadata/transfer/clone, workflow execution states and jobs, or when locating the code for a domain concept or migrating logic out of `app/services`.
tools: rg, glob, view
---

# IRIDA Next Domain Model (index)

**Overview.** Everything hangs off a `Namespace` tree (STI): `Group`s nest up to 10 deep; each `Project` has a `Namespaces::ProjectNamespace` under a group or a user's personal `Namespaces::UserNamespace`; samples belong to projects. Each namespace has a `Route` holding its `full_path` (e.g. `group-1/subgroup-1/project-1`). Members, bots, group links, attachments and automated workflows attach to namespaces; access is computed per namespace by `Member.effective_access_level`.

## Rules agents most often get wrong

- **Group links give a group access to a namespace:** a `NamespaceGroupLink` shares a `namespace` (group or project) **with** a `group`, so the group's members gain access to that namespace. They count only when the user has no membership on the namespace or its ancestors.
- **Access inherits down:** a membership or link on a group applies to all its subgroups and projects. Always use `Member.effective_access_level` (or the policy), never a direct `Member` lookup on one namespace.
- **Use the traversal helpers** (`self_and_ancestors`, `self_and_descendants`, `*_of_type`, `*_ids` in `app/models/namespaces/traversal/`); never write recursive SQL.
- **`app/services/` is legacy:** put logic in models/concerns, and move every in-service `authorize!` to the controller or GraphQL mutation when migrating (see `AGENTS.md`).
- **Transfer keeps a sample's `id` and PUID; clone creates a new PUID.** A workflow execution's `cleaned` is a flag, not a state.

## Reference files

- [namespaces-and-access.md](namespaces-and-access.md) — read when touching the namespace tree, routes/paths, members and access levels, group links, bots, personal access tokens, or policies.
- [samples-and-metadata.md](samples-and-metadata.md) — read when working on samples, metadata and provenance, metadata templates, attachments, PUIDs, sample transfer/clone, or data exports.
- [workflow-executions.md](workflow-executions.md) — read when working on workflow execution states, the job lifecycle, cancellation, GA4GH WES, automated runs, or pipeline configuration.
- [code-map.md](code-map.md) — read to find where a concept lives (routes, GraphQL and schema regeneration, jobs, components, forms), for cross-cutting concerns (activity, logidze, paranoia, `Current`, Flipper), or for the controllers/mutations in service-migration scope.

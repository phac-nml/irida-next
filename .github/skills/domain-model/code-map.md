# Code map

Part of the [domain-model skill](SKILL.md). A map, not a spec: confirm details in the files named here.

## Cross-cutting

- Activity: `TrackActivity` includes `PublicActivity::Common`. Activities are created explicitly (e.g. `namespace.create_activity key: "namespaces_project_namespace.samples.clone", …`) and rendered by `human_readable_activity`.
- Audit history (`has_logidze`): Attachment, AutomatedWorkflowExecution, DataExport, Member, MetadataTemplate, Namespace, NamespaceBot, NamespaceGroupLink, PersonalAccessToken, Sample, SamplesWorkflowExecution, User, WorkflowExecution. History views use the `History` concern.
- Soft delete (`acts_as_paranoid`): Attachment, Member, MetadataTemplate, Namespace, NamespaceBot, NamespaceGroupLink, PersonalAccessToken, Project, Route, Sample, SamplesWorkflowExecution, User, WorkflowExecution.
- `Current` (`app/models/current.rb`): `user` (set in `ApplicationController`) and `token` (set in `IridaSchema`).
- Flipper: flags declared in `config/features.yml` are added at boot (`config/initializers/flipper.rb`). Every flag is enabled in the test environment; in development, flags with `enable_in_development: true` are enabled. Admins can toggle `admin_manageable` flags.

## Where things live

- Routes: `config/routes.rb` draws `config/routes/*.rb` (`group`, `project`, `profile`, `dashboard`, `user`, `api`, `attachments`, `activities`, `system`, `development`, `workflow_executions`). Project routes are `*namespace_id/:project_id` (`module: :projects`, `as: :namespace_project`). Group routes are `-/groups/*id` / `-/groups/*group_id/-/…` plus the canonical `*id`.
- GraphQL: `app/graphql/` — `types/`, `mutations/` (`BaseMutation`), `resolvers/`, `connections/`, `irida_schema.rb`. `app/graphql/schema.graphql` is the contract: regenerate with `bin/rails graphql:dump_schema`; `test/graphql/irida_schema_test.rb` fails when it's stale.
- Jobs: `app/jobs/` (GoodJob). Components: `Pathogen::*` (from the `pathogen_view_components` gem) first, app components in `app/components/`, legacy ones in `app/components/viral/`; Lookbook previews in `test/components/previews/`.
- Form objects: `app/forms/` — ActiveModel validation of multi-field UI input (e.g. `Projects::TransferForm`, `ConcatenationForm`) before the domain call.

## Concept → files

| Concept               | Files                                                                                                        |
| --------------------- | ------------------------------------------------------------------------------------------------------------ |
| Namespace tree, paths | `app/models/namespace.rb`, `group.rb`, `namespaces/*.rb`, `concerns/routable.rb`, `route.rb`                 |
| Hierarchy queries     | `app/models/namespaces/traversal/route_based.rb`, `route_based_scopes.rb`                                    |
| Access                | `app/models/member.rb`, `namespace_group_link.rb`, `namespace_bot.rb`, `app/policies/`                       |
| Tokens / API auth     | `app/models/personal_access_token.rb`, `lib/irida/auth.rb`, `app/policies/graphql_policy.rb`                 |
| Samples & metadata    | `app/models/sample.rb`, `metadata_template.rb`, `app/services/samples/`                                      |
| Attachments           | `app/models/attachment.rb`, `app/services/attachments/`                                                      |
| PUIDs                 | `app/models/concerns/has_puid.rb`, `lib/irida/persistent_unique_id.rb`                                       |
| Workflow runs         | `app/models/workflow_execution.rb`, `samples_workflow_execution.rb`, `app/jobs/workflow_executions/`         |
| Automated runs        | `app/models/automated_workflow_execution.rb`, `app/subscribers/`, `app/jobs/automated_workflow_executions/`  |
| Pipelines / WES       | `lib/irida/pipelines.rb`, `config/pipelines/`, `config/schemas/`, `lib/integrations/ga4gh_wes_api/`          |
| Exports               | `app/models/data_export.rb`, `app/jobs/data_exports/`                                                        |
| Flags                 | `config/features.yml`, `config/initializers/flipper.rb`                                                      |

## Service migration scope

Look up the current callers instead of relying on totals:

- Controllers and concerns: `rg -l 'Service(V[0-9]+)?\.new' app/controllers`
- GraphQL mutations: `rg -l 'Service(V[0-9]+)?\.new' app/graphql`
- Jobs: `rg -l 'Service(V[0-9]+)?\.new' app/jobs` (includes `Samples::TransferJobV2`, which calls `TransferServiceV2.new`)
- Controllers that reach services only through a job, e.g. `samples/transfers_controller.rb` / `samples/clones_controller.rb` via `Samples::TransferJob` / `CloneJob`: follow the `perform_later` calls to the jobs above.
- Access checks to move: `rg -n 'authorize!|authorized_scope' app/services`. Progress broadcasting to move: `rg -l update_progress_bar app/services`.

Examples by area (not exhaustive):

- Shared controller concerns (`app/controllers/concerns/`): `attachment_actions`, `bot_actions`, `bot_personal_access_token_actions`, `membership_actions`, `share_actions`, `workflow_execution_actions`
- Projects & samples: `projects_controller`, `projects/samples_controller`, `projects/samples/attachments_controller`, `projects/samples/attachments/concatenations_controller`, `projects/samples/attachments/deletions_controller`, `projects/samples/metadata_controller`, `projects/samples/metadata/deletions_controller`, `projects/automated_workflow_executions_controller`, `samples/deletions_controller`, `samples/metadata_controller`
- Groups: `groups_controller`
- Workflow executions: `workflow_executions_controller`
- Data exports: `data_exports_controller`
- Profile & tokens: `profiles_controller`, `profiles/preferences_controller`, `profiles/personal_access_tokens_controller`, `profiles/experimental_features_controller`, `integration_access_token_controller`

When migrating, every `authorize!` under `app/services/` must move to the controller or GraphQL mutation and every `authorized_scope` filter must still apply (never drop one); see [authorization/migrating-service-auth.md](../authorization/migrating-service-auth.md). `update_progress_bar` broadcasting moves to a concern or job.

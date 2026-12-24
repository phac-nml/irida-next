# Migrating authorization out of services

Part of the [authorization skill](SKILL.md). `BaseService` includes `ActionPolicy::Behaviour` with `authorize :user, through: :current_user`, so services call `authorize!` themselves: 59 calls under `app/services/`. By folder: `samples` 12, `attachments`, `groups` and `workflow_executions` 6 each, `projects` 5, `personal_access_tokens`, `data_exports` and `automated_workflow_executions` 4 each, `members`, `group_links` and the `base_*` classes 3 each, `bots` 2, `users` 1. Moving a service's logic to a model or concern removes them, so each check must move to every caller.

## Checklist

1. **List the checks:** `rg -n "authorize!|authorize_new_project" <service file and its Base*Service>`. Inherited checks count, e.g. `BaseSampleCloneService` (`clone_sample?`), `BaseSampleDestroyService` (`destroy_sample?`) and `BaseSampleService#authorize_new_project` (the target-project check for transfer/clone).
2. **List every caller:** `rg -n "<ServiceClass>.new"` across `app/controllers`, `app/controllers/concerns`, `app/graphql/mutations`, `app/jobs` and other services. The service-migration scope is in [domain-model/code-map.md](../domain-model/code-map.md).
3. **Add each check to each caller,** keeping the same record, rule and conditions. For example, transfer authorizes the source (group or project) with `transfer_sample?`, then the target project with `transfer_sample_into_project?`. A conditional check like `group_namespace? ? namespace : namespace.project` moves with its condition.
4. **Jobs:** services run from jobs re-check access when the job runs, with the job's `current_user`. After migration, the controller authorizes when it enqueues the job. Decide explicitly whether the job must re-check (e.g. access revoked while queued) and keep a check there if so.
5. **Error handling:** no service rescues `ActionPolicy::Unauthorized` today, so a denial propagates: controllers render 401 via `rescue_from`, and GraphQL returns an `unauthorized` error. A check moved to the caller keeps that behaviour.
6. **Tests:** keep or add a denied-path test for each caller (see [testing.md](testing.md)), then leave the service as a thin delegator or delete it.

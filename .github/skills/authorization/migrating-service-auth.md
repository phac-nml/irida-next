# Migrating authorization out of services

Part of the [authorization skill](SKILL.md). `BaseService` includes `ActionPolicy::Behaviour` with `authorize :user, through: :current_user`, so services enforce access themselves in two ways:

- **Record checks:** `authorize!` denies the whole action.
- **Scope filters:** `authorized_scope` quietly narrows the records a service acts on, e.g. to the submitted sample IDs the user may touch.

List them with `rg -n 'authorize!|authorized_scope' app/services`. Many services do both. `BaseSampleDestroyService` authorizes `destroy_sample?` on the namespace, then `Groups::Samples::DestroyService` scopes the submitted IDs to samples the user owns. Moving a service's logic to a model or concern removes both kinds, so each one must move to every caller. Moving only the `authorize!` lets a user act on IDs they can't access.

## Checklist

1. **List the checks:** `rg -n "authorize!|authorized_scope|authorize_new_project|filter_sample_ids" <service file and its Base*Service>`. Inherited checks count, e.g. `BaseSampleCloneService` (`clone_sample?`), `BaseSampleDestroyService` (`destroy_sample?`), `BaseSampleService#authorize_new_project` (the target-project check for transfer/clone) and `BaseSampleService#filter_sample_ids` (an `authorized_scope` over the submitted IDs).
2. **List every caller:** `rg -n "<ServiceClass>(V[0-9]+)?\.new"` across `app/controllers`, `app/controllers/concerns`, `app/graphql/mutations`, `app/jobs` and other services. The service-migration scope is in [domain-model/code-map.md](../domain-model/code-map.md).
3. **Move each check to each caller,** keeping the same record, rule, scope and conditions. For example, transfer authorizes the source (group or project) with `transfer_sample?`, then the target project with `transfer_sample_into_project?`, and scopes the submitted IDs to authorized samples. A conditional check like `group_namespace? ? namespace : namespace.project` moves with its condition. A scope filter belongs where the records are loaded (model scope or caller), not only in the controller's up-front check.
4. **Jobs: keep job-time checks by default.** Jobs that call services re-check access, and re-filter IDs, when they run, with the job's `current_user`. For example, `Samples::TransferJobV2` calls `authorize_transfer` and `filter_sample_ids` when it runs. Access can change between enqueue and run, so keep those checks in the job (or the model method it calls) as well as authorizing in the controller that enqueues it. Drop one only with an explicit, reviewed reason.
5. **Error handling:** no service rescues `ActionPolicy::Unauthorized` today, so a denial propagates: controllers render 401 via `rescue_from`, and GraphQL returns an `unauthorized` error. A check moved to the caller keeps that behaviour. Scope filters don't raise; they act on fewer records.
6. **Tests** (see [testing.md](testing.md)): for each caller, keep or add
   - a denied-path test;
   - a mixed-access test: submit IDs the user can and can't access, and assert only the permitted ones change;
   - for jobs, a revoked-while-queued test: enqueue, remove the user's membership, run the job, and assert nothing changes.

   Then leave the service as a thin delegator or delete it.

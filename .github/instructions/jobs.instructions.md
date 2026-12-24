---
applyTo: "app/jobs/**,test/jobs/**"
---

# Background Job Guidelines (GoodJob)

- Inherit from `ApplicationJob` (or a domain base such as `WorkflowExecutionJob`) and use `queue_as :default`.
- Jobs may be retried, resumed or run on another instance: keep them idempotent. `ApplicationJob` sets no default `retry_on`/`discard_on`, so declare them explicitly for expected failures.
- Long multi-step work uses `ActiveJob::Continuable` (`step :name`, with a cursor via `start:` and `step.advance!`); a resumed job re-runs the interrupted step from its cursor, so each step must be safe to repeat.
- Include `WithResponsible` when a job changes `logidze`-audited records: it records `job.arguments.second` as the responsible user, so pass the acting user as the second `perform` argument.
- Include `RetriesTransientBlobErrors` when a job reads or writes Active Storage blobs. Jobs calling GA4GH WES follow the workflow-execution jobs' `retry_on Integrations::ApiExceptions::*` pattern.
- Jobs acting for a user re-check access when they run (access can change while queued): see the authorization skill's [migrating-service-auth.md](../skills/authorization/migrating-service-auth.md).
- Workers run separately from web, possibly on another host (no local-disk handoff, cron in the worker): see the [deployment-and-auth skill](../skills/deployment-and-auth/SKILL.md).

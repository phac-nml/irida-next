# Workflow executions

Part of the [domain-model skill](SKILL.md). A map, not a spec: confirm details in the files named here.

- `WorkflowExecution` (logidze, paranoid): `submitter`, `namespace` (Group or Project namespace), `metadata` (`pipeline_id`, `workflow_version`; schema `config/schemas/workflow_execution_metadata.json`), `workflow_params`, `run_id`, `inputs`, `outputs`, `stdout`/`stderr`, and boolean `cleaned`, `update_samples`, `email_notification`.
- States (`enum :state`): `initial`, `prepared`, `submitted`, `running`, `completing`, `completed`, `error`, `canceling`, `canceled`. `cleaned` is a flag, not a state. `cancellable?` = initial/prepared/submitted/running; `deletable?` = completed/error/canceled **and** cleaned.
- Lifecycle (jobs in `app/jobs/workflow_executions/`, sharing `WorkflowExecutionJob#validate_initial_state` / `update_state`):
  1. `WorkflowExecutions::CreateService` → `initial` → `WorkflowExecutionPreparationJob` (samplesheet and inputs) → `prepared`.
  2. `WorkflowExecutionSubmissionJob` (`SubmissionService` → WES) → `submitted` with `run_id`.
  3. `WorkflowExecutionStatusJob` polls `StatusService` and re-enqueues itself. WES running → `running`; `COMPLETE` → `completing`; max run time exceeded → `canceling`; WES errors → `error`.
  4. `WorkflowExecutionCompletionJob` attaches outputs, writes metadata back to samples (`Samples::Metadata::UpdateService`) when `update_samples?`, then sets `completed`.
  5. `WorkflowExecutionCleanupJob` attaches stdout/stderr, deletes the blob run directory, and sets `cleaned = true`. It also runs after `error` and `canceled`.
  - Cancel (`CancelService`): runs already sent to WES go `canceling` → `WorkflowExecutionCancelationJob` → `canceled`. `initial` runs become `canceled` and cleaned immediately; `prepared` runs become `canceled` and get a cleanup job.
- `SamplesWorkflowExecution` joins a run to each sample with per-sample `samplesheet_params`, `inputs` and `outputs`.
- `AutomatedWorkflowExecution`: per-project-namespace pipeline configuration.
  - Adding paired-end attachments to a sample makes `Attachments::CreateService` trigger `AutomatedWorkflowExecutions::LaunchJob`, submitted by the project's `automation_bot`.
  - With the `automated_workflow_execution_subscriber` flag on, the service instead emits `Rails.event.notify("attachments.create")`, and `AutomatedWorkflowExecutionSubscriber` (`app/subscribers/`, registered in `config/initializers/subscribers.rb`) enqueues the launch.
- GA4GH WES client: `lib/integrations/ga4gh_wes_api/v1/` (WES states in `states.rb`); the endpoint comes from `GA4GH_WES_URL` or credentials `ga4gh_wes` (`config/application.rb`). The services that talk to WES (`submission`, `status`, `cancelation`, `run_log_fetch` under `app/services/workflow_executions/`) are the real external orchestration.
- Pipelines: `Irida::Pipelines` (`lib/irida/pipelines.rb`, loaded by `config/initializers/pipelines.rb`).
  - Reads `config/pipelines/<RAILS_ENV>.json` if present (tests use `test.json`), else `config/pipelines/pipelines.json`, validated by `config/schemas/pipelines_schema.json`.
  - Each version's `nextflow_schema.json` / `assets/schema_input.json` is cached under `private/pipelines`.
  - Workflow execution routes are drawn only when pipelines exist; `SKIP_PIPELINE_INITIALIZATION` skips loading.
  - Deployments typically mount their own `pipelines.json` (see [deployment-and-auth/docker-and-instances.md](../deployment-and-auth/docker-and-instances.md)). Never hard-code pipelines or versions from the committed file. A removed pipeline comes back from `find_pipeline_by` as an `unknown?` placeholder (`disabled?` is true), so existing workflow executions and automated workflows that reference it must keep working: check `unknown?` the way `validate_workflow_available`, `CreateService` and `PipelineResolver` do. Tests load `config/pipelines/test.json` because the initializer prefers `config/pipelines/<RAILS_ENV>.json`.

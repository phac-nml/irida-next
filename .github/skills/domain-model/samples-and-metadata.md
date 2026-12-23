# Samples, metadata, attachments and exports

Part of the [domain-model skill](SKILL.md). A map, not a spec: confirm details in the files named here.

## Samples and attachments

- `Sample` (`app/models/sample.rb`; logidze, paranoid, `HasPuid` `SAM`): `belongs_to :project` (counter cache); name unique per project. `metadata` is jsonb (key → value). `metadata_provenance` is jsonb (key → `{ "source" => "user" | "analysis", "id" => user or workflow execution id, "updated_at" }`). `metadata_with_provenance` renders both. `updatable_field?` is true only for user-sourced keys, so the samples table doesn't offer editing of analysis-written values.
- `MetadataTemplate`: named `fields` lists owned by a group or project namespace (`Namespace::MetadataTemplateable`).
- `Attachment` (logidze, paranoid, `HasPuid` `ATT`): polymorphic `attachable` — `Sample`, `Namespace`, or the `outputs` of `WorkflowExecution` / `SamplesWorkflowExecution`. `has_one_attached :file`; `metadata` jsonb holds `format`, `compression`, and paired-end `type` / `associated_attachment_id`. Creating one touches the attachable's `attachments_updated_at`. File handling must work with any storage service and across instances: see [deployment-and-auth](../deployment-and-auth/SKILL.md) and its [docker-and-instances.md](../deployment-and-auth/docker-and-instances.md).
- PUIDs: `HasPuid` + `Irida::PersistentUniqueId` generate `<app_prefix>_<model_prefix>_<10 base32 chars from the creation time>` (e.g. `INXT_SAM_AAAAAAAAAA`), retrying on collision; `dup` clears the PUID. Primary keys are UUIDs.
- **Transfer** (`Samples::TransferService`, or `TransferServiceV2` behind the `v2_sample_transfer` flag; run via `Samples::TransferJob`/`TransferJobV2` from the UI, called directly from GraphQL):
  - Moves rows with `update_all(project_id:)` under a Postgres advisory lock, so `id` and PUID are kept.
  - Skips samples whose name already exists in the target project.
  - Maintainers may only move samples between projects that share an ancestor.
  - With `prevent_sample_deletions_and_transfers_with_active_workflows` on, samples in active runs are blocked.
  - Updates metadata summaries, sample counts and activities.
- **Clone** (`Projects::Samples::CloneService` / `Groups::Samples::CloneService`, via `Samples::CloneJob`):
  - `sample.dup` into the target project with a new PUID; metadata and provenance are copied.
  - Attachments are re-created on the clone, pointing at the same blobs.
  - Name conflicts are reported and skipped.

## Data exports

`DataExport` (logidze, not paranoid; owned by `user`): `export_type` `sample` | `analysis` | `linelist`, `status` `processing` → `ready`. `DataExports::CreateJob` builds a zip plus manifest (or a linelist spreadsheet in `linelist_format`), sets `expires_at` to three business days out, and mails the user if `email_notification`. `DataExports::CleanupJob` removes expired exports.

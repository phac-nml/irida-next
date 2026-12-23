---
applyTo: "app/jobs/**/*.rb,test/jobs/**/*_test.rb"
---
# Active Job Guidelines (`app/jobs`)

Every job under `app/jobs` must be **idempotent**: running it again after it fails, retries, is interrupted, or is resumed must give the same final result as one clean run. That means no duplicate records, activities, or broadcasts, and no double-counted counters. Build this on `ActiveJob::Continuable` (Rails 8.1). See `Samples::TransferJobV2` (`app/jobs/samples/transfer_job_v2.rb`) and `ResetSamplesCountJob` (`app/jobs/reset_samples_count_job.rb`) for reference implementations.

## Writing jobs

- Inherit from `ApplicationJob` and `include ActiveJob::Continuable`. Split the work in `perform` into named `step`s; a step can be a block or a private `*_step(step)` method.
- Code in `perform` outside a `step` runs again on **every** run and resume. Keep it to read-only setup (loading records, authorization checks, building collaborators). Never write data there.
- A completed step is skipped on resume. An in-progress step restarts from its last saved cursor, so **work done since the last checkpoint runs again**. Every unit of work between checkpoints must be safe to repeat. Ways to make it safe:
  - Iterate in a stable order and checkpoint after each unit, with `step.advance!` (index cursor, `start: 0`) or `step.advance! from: record.id` together with `find_each(start: step.cursor)`. `step.set!` works for custom cursors. Don't use an index cursor over a collection the step itself shrinks or reorders.
  - Write absolute state, not deltas: recompute counters (`reset_counters`, `update_columns` with a recalculated value) instead of `increment`/`decrement`.
  - Use upserts, `find_or_create_by`, unique indexes, or "already done" guards (e.g. a state column, or tagging records with `job_id` as `TransferJobV2` does) so a repeated unit doesn't create a second copy.
  - Wrap each unit's database writes in a transaction so an interruption can't leave it half-applied.
- External side effects (WES/Nextflow submissions, emails, Turbo broadcasts, blob uploads) can't be rolled back. Put each one in its own step, or guard it with persisted state (e.g. check `WorkflowExecution` state or a stored run ID before submitting) so a resume doesn't repeat it.
- Cursors and step state are serialized with the job, so they must be serializable as Active Job arguments (integers, strings, arrays, GlobalID records). Don't store anything you can recompute from the database.
- Use `isolated: true` for slow steps that should always start in a fresh job execution. Set `max_resumptions`/`resume_options` only when the defaults don't fit, and keep `retry_on`/`discard_on` consistent with continuation (`resume_errors_after_advancing` defaults to `true`).
- Also: use meaningful queue names and priorities (`queue_as`, `queue_with_priority`), set a retry policy suited to each job, and enqueue with `perform_later`.

## Testing jobs

Job tests live in `test/jobs/` (mirroring `app/jobs/`), use fixtures, and `include ActiveJob::Continuation::TestHelper`. Beyond the happy path, write a separate, focused test for **each** idempotency edge case that applies to the job:

- **Interrupted after each step:** use `interrupt_job_after_step(JobClass, :step_name) { perform_enqueued_jobs(only: JobClass) }`. Assert that later steps haven't run yet, then resume with `perform_enqueued_jobs` and assert the final state. Cover every step boundary, not just the first.
- **Interrupted mid-step:** for every step with a cursor, use `interrupt_job_during_step(JobClass, :step_name, cursor: n)`. Use fixtures with more than one item so the cursor actually skips work. After resuming, assert that items before the cursor weren't processed again (e.g. seed a sentinel value the job would overwrite, as `ResetSamplesCountJob`'s tests do) and that items after it were.
- **Run twice:** run the same job to completion twice (or `perform_now` again) and assert no duplicate records, activities, broadcasts, or external calls, and no double-applied counters or metadata.
- **Failure and retry:** when a step can raise, force the error and assert that the retried or resumed run still ends in the correct state without repeating side effects that already finished.
- **Pre-checks and no-ops:** when setup outside the steps can short-circuit (missing records, failed authorization, empty input), assert that the job finishes cleanly and that a resume doesn't do partial work.
- **External side effects:** assert they happen exactly once across interruption and resume (e.g. `assert_enqueued_jobs`, `assert_turbo_stream_broadcasts`, or a narrow `mocha` expectation such as `.once` for WES calls).

When changing an existing job that isn't `Continuable` yet, convert it and add these tests as part of the change.

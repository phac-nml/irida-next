# frozen_string_literal: true

require "active_job/continuation/test_helper"
require "test_helper"
require "test_helpers/faraday_test_helpers"

module WorkflowExecutions
  class WorkflowExecutionPreparationJobTest < ActiveJob::TestCase
    include FaradayTestHelpers
    include ActiveJob::Continuation::TestHelper

    def setup
      @workflow_execution = workflow_executions(:irida_next_example_new)
      @workflow_execution_canceling = workflow_executions(:irida_next_example_canceling)
      @workflow_execution_completed = workflow_executions(:irida_next_example_completed)
    end

    def teardown
      # reset connections after each test to clear cache
      Faraday.default_connection = nil
    end

    test "successful job execution" do
      perform_enqueued_jobs(only: WorkflowExecutionPreparationJob) do
        WorkflowExecutionPreparationJob.perform_later(@workflow_execution)
      end

      assert_performed_jobs(1, only: WorkflowExecutionPreparationJob)
      assert_enqueued_jobs(1, only: WorkflowExecutionSubmissionJob)
      @workflow_execution.reload.state.to_sym == :prepared
    end

    test "successful execution with early exit due to user canceling job" do
      perform_enqueued_jobs(only: WorkflowExecutionPreparationJob) do
        WorkflowExecutionPreparationJob.perform_later(@workflow_execution_canceling)
      end

      assert_enqueued_jobs(0)
      @workflow_execution_canceling.reload.state.to_sym == :canceling
    end

    test "successful invalid execution" do
      perform_enqueued_jobs(only: WorkflowExecutionPreparationJob) do
        WorkflowExecutionPreparationJob.perform_later(@workflow_execution_completed)
      end

      assert_performed_jobs(1, only: WorkflowExecutionPreparationJob)
      assert_enqueued_jobs(1, only: WorkflowExecutionCleanupJob)
      assert_enqueued_jobs(2, only: Turbo::Streams::BroadcastStreamJob)
      @workflow_execution_completed.reload.state.to_sym == :error
    end

    test "prepare workflow_execution with valid params" do
      @workflow_execution = workflow_executions(:irida_next_example)

      assert @workflow_execution.initial?

      @workflow_execution.create_logidze_snapshot!
      assert_equal 1, @workflow_execution.log_data.version
      assert_equal 1, @workflow_execution.log_data.size

      assert_difference -> { ActiveStorage::Attachment.count } => 2 do
        perform_enqueued_jobs(only: WorkflowExecutionPreparationJob) do
          WorkflowExecutionPreparationJob.perform_later(@workflow_execution)
        end
        @workflow_execution.reload
      end

      assert_equal 1, @workflow_execution.inputs.size
      assert_equal 1, @workflow_execution.samples_workflow_executions.first.inputs.size

      assert @workflow_execution.workflow_params.key? "input"
      assert @workflow_execution.workflow_params.key? "outdir"
      assert_match @workflow_execution.inputs.first.blob.key, @workflow_execution.workflow_params["input"]
      assert @workflow_execution.workflow_params["outdir"].ends_with?("/")
      assert @workflow_execution.blob_run_directory

      samplesheet_headers = %w[sample fastq_1 fastq_2]
      sample1_row = [ @workflow_execution.samples_workflow_executions.first.sample.puid,
                     ActiveStorage::Blob.service.path_for(
                       format("%<run_dir>s/input/Sample_%<sample_id>s/%<filename>s",
                              run_dir: @workflow_execution.blob_run_directory,
                              sample_id: @workflow_execution.samples_workflow_executions.first.sample.id,
                              filename: attachments(:attachment1).filename)
                     ),
                     "" ]
      # ensure samplesheet csv has the correct order
      samplesheet_csv = CSV.parse(@workflow_execution.inputs.first.blob.download)
      assert_equal samplesheet_headers, samplesheet_csv[0]
      assert_equal sample1_row, samplesheet_csv[1]

      assert_equal "prepared", @workflow_execution.state

      @workflow_execution.create_logidze_snapshot!
      assert_equal 2, @workflow_execution.log_data.version
      assert_equal 2, @workflow_execution.log_data.size
    end

    test "prepare workflow_execution with valid params with interrupts" do
      @workflow_execution = workflow_executions(:irida_next_example_three_samples)

      assert @workflow_execution.initial?

      WorkflowExecutionPreparationJob.perform_later(@workflow_execution)
      assert_difference -> { ActiveStorage::Attachment.count } => 0 do
        interrupt_job_after_step(WorkflowExecutionPreparationJob, :pipeline_validation) do
          perform_enqueued_jobs(only: WorkflowExecutionPreparationJob)
        end
      end
      @workflow_execution.reload

      assert @workflow_execution.initial?
      assert_equal 0, @workflow_execution.inputs.size
      assert_equal 0, @workflow_execution.samples_workflow_executions.first.inputs.size
      assert_performed_jobs(1, only: WorkflowExecutionPreparationJob)
      assert_enqueued_jobs(1, only: WorkflowExecutionPreparationJob)
      assert_enqueued_jobs(0, only: WorkflowExecutionSubmissionJob)

      assert_difference -> { ActiveStorage::Attachment.count } => 3 do
        interrupt_job_during_step(WorkflowExecutionPreparationJob, :copy_attachments_to_run_dir, cursor: [ 1, 1 ]) do
          perform_enqueued_jobs(only: WorkflowExecutionPreparationJob)
        end
      end
      @workflow_execution.reload

      assert @workflow_execution.initial?
      assert_equal 0, @workflow_execution.inputs.size
      assert_equal 2, @workflow_execution.samples_workflow_executions.sort_by(&:id)[0].inputs.size # rubocop:disable Style/RedundantSort
      assert_equal 1, @workflow_execution.samples_workflow_executions.sort_by(&:id)[1].inputs.size
      assert_equal 0, @workflow_execution.samples_workflow_executions.sort_by(&:id)[2].inputs.size
      assert_performed_jobs(2, only: WorkflowExecutionPreparationJob)
      assert_enqueued_jobs(1, only: WorkflowExecutionPreparationJob)
      assert_enqueued_jobs(0, only: WorkflowExecutionSubmissionJob)

      assert_difference -> { ActiveStorage::Attachment.count } => 3 do
        interrupt_job_after_step(WorkflowExecutionPreparationJob, :copy_attachments_to_run_dir) do
          perform_enqueued_jobs(only: WorkflowExecutionPreparationJob)
        end
      end
      @workflow_execution.reload

      assert @workflow_execution.initial?
      assert_equal 0, @workflow_execution.inputs.size
      assert_equal 2, @workflow_execution.samples_workflow_executions[0].inputs.size
      assert_equal 2, @workflow_execution.samples_workflow_executions[1].inputs.size
      assert_equal 2, @workflow_execution.samples_workflow_executions[2].inputs.size
      assert_performed_jobs(3, only: WorkflowExecutionPreparationJob)
      assert_enqueued_jobs(1, only: WorkflowExecutionPreparationJob)
      assert_enqueued_jobs(0, only: WorkflowExecutionSubmissionJob)

      assert_difference -> { ActiveStorage::Blob.unattached.count } => 1 do
        interrupt_job_after_step(WorkflowExecutionPreparationJob, :create_samplesheet_blob) do
          perform_enqueued_jobs(only: WorkflowExecutionPreparationJob)
        end
      end
      @workflow_execution.reload

      assert @workflow_execution.initial?
      assert_equal 0, @workflow_execution.inputs.size
      assert_equal 2, @workflow_execution.samples_workflow_executions[0].inputs.size
      assert_equal 2, @workflow_execution.samples_workflow_executions[1].inputs.size
      assert_equal 2, @workflow_execution.samples_workflow_executions[2].inputs.size
      assert_performed_jobs(4, only: WorkflowExecutionPreparationJob)
      assert_enqueued_jobs(1, only: WorkflowExecutionPreparationJob)
      assert_enqueued_jobs(0, only: WorkflowExecutionSubmissionJob)

      assert_difference -> { ActiveStorage::Attachment.count } => 1, -> { ActiveStorage::Blob.unattached.count } => -1 do
        interrupt_job_after_step(WorkflowExecutionPreparationJob, :attach_samplesheet_blob) do
          perform_enqueued_jobs(only: WorkflowExecutionPreparationJob)
        end
      end
      @workflow_execution.reload

      assert @workflow_execution.initial?
      assert_equal 1, @workflow_execution.inputs.size
      assert_equal 2, @workflow_execution.samples_workflow_executions[0].inputs.size
      assert_equal 2, @workflow_execution.samples_workflow_executions[1].inputs.size
      assert_equal 2, @workflow_execution.samples_workflow_executions[2].inputs.size
      assert_performed_jobs(5, only: WorkflowExecutionPreparationJob)
      assert_enqueued_jobs(1, only: WorkflowExecutionPreparationJob)
      assert_enqueued_jobs(0, only: WorkflowExecutionSubmissionJob)

      interrupt_job_after_step(WorkflowExecutionPreparationJob, :update_state_step) do
        perform_enqueued_jobs(only: WorkflowExecutionPreparationJob)
      end
      @workflow_execution.reload

      assert_equal "prepared", @workflow_execution.state
      assert_equal 1, @workflow_execution.inputs.size
      assert_equal 2, @workflow_execution.samples_workflow_executions[0].inputs.size
      assert_equal 2, @workflow_execution.samples_workflow_executions[1].inputs.size
      assert_equal 2, @workflow_execution.samples_workflow_executions[2].inputs.size
      assert_performed_jobs(6, only: WorkflowExecutionPreparationJob)
      assert_enqueued_jobs(1, only: WorkflowExecutionPreparationJob)
      assert_enqueued_jobs(0, only: WorkflowExecutionSubmissionJob)

      perform_enqueued_jobs(only: WorkflowExecutionPreparationJob)
      @workflow_execution.reload

      assert_equal "prepared", @workflow_execution.state
      assert_equal 1, @workflow_execution.inputs.size
      assert_equal 2, @workflow_execution.samples_workflow_executions[0].inputs.size
      assert_equal 2, @workflow_execution.samples_workflow_executions[1].inputs.size
      assert_equal 2, @workflow_execution.samples_workflow_executions[2].inputs.size
      assert_performed_jobs(7, only: WorkflowExecutionPreparationJob)
      assert_enqueued_jobs(0, only: WorkflowExecutionPreparationJob)
      assert_enqueued_jobs(1, only: WorkflowExecutionSubmissionJob)
    end

    test "retrying after a transient upload failure for the samplesheet blob leaves no orphaned blob row" do
      @workflow_execution = workflow_executions(:irida_next_example)

      assert @workflow_execution.initial?

      # Simulate a transient failure during the storage-service upload itself (e.g. a dropped connection
      # mid-transfer). Because create_samplesheet_blob uploads before saving the blob row, no row should be
      # left behind, and a retry should be able to rebuild and upload from scratch without hitting
      # ActiveRecord::RecordNotUnique.
      #
      # ActiveJob::Continuable catches step errors internally and automatically re-enqueues the job rather
      # than propagating them, so the failure/retry happens within a single perform_enqueued_jobs block,
      # same as the per-sample-input retry test below.
      failed_once = false
      upload_failure_interceptor = Module.new do
        define_method(:upload_without_unfurling) do |io|
          unless failed_once
            failed_once = true
            raise Errno::ECONNRESET, "Simulated transient upload failure"
          end

          super(io)
        end
      end
      ActiveStorage::Blob.prepend(upload_failure_interceptor)

      assert_difference -> { ActiveStorage::Blob.count } => 2, -> { ActiveStorage::Attachment.count } => 2 do
        perform_enqueued_jobs(only: WorkflowExecutionPreparationJob) do
          WorkflowExecutionPreparationJob.perform_later(@workflow_execution)
        end
      end
      @workflow_execution.reload

      assert_performed_jobs(2, only: WorkflowExecutionPreparationJob)
      assert_equal "prepared", @workflow_execution.state
      assert_equal 1, @workflow_execution.inputs.size
      # Confirms the retried upload didn't leave a duplicate blob behind at the same deterministic key.
      assert_equal 1, ActiveStorage::Blob.where(key: "#{@workflow_execution.blob_run_directory}/samplesheet.csv").count
    end

    test "retrying after a transient attach failure for the samplesheet does not raise a duplicate blob " \
         "key error" do
      @workflow_execution = workflow_executions(:irida_next_example)

      assert @workflow_execution.initial?

      # Run up to (but not including) create_samplesheet_blob so blob_run_directory is assigned, then
      # simulate a transient failure that occurs after the samplesheet blob has been fully created (row +
      # upload) by create_samplesheet_blob, but before attach_samplesheet_blob's attach completes. On
      # resume, create_samplesheet_blob recomputes the same deterministic samplesheet key and must reuse
      # (rather than recreate) the already-persisted blob.
      WorkflowExecutionPreparationJob.perform_later(@workflow_execution)
      interrupt_job_after_step(WorkflowExecutionPreparationJob, :copy_attachments_to_run_dir) do
        perform_enqueued_jobs(only: WorkflowExecutionPreparationJob)
      end
      @workflow_execution.reload

      orphaned_blob = ActiveStorage::Blob.create_and_upload!(
        io: StringIO.new("sample,fastq_1,fastq_2\n"),
        filename: "samplesheet.csv",
        key: "#{@workflow_execution.blob_run_directory}/samplesheet.csv"
      )

      assert_difference -> { ActiveStorage::Blob.count } => 0, -> { ActiveStorage::Attachment.count } => 1 do
        perform_enqueued_jobs(only: WorkflowExecutionPreparationJob)
      end
      @workflow_execution.reload

      assert_equal "prepared", @workflow_execution.state
      assert_equal 1, @workflow_execution.inputs.size
      assert_equal orphaned_blob.id, @workflow_execution.inputs.first.blob.id
    end

    test "retrying after a transient attach failure for a per-sample input does not raise a duplicate blob " \
         "key error" do
      @workflow_execution = workflow_executions(:irida_next_example_three_samples)
      target_sample_workflow_execution = @workflow_execution.samples_workflow_executions.order(:id).first
      target_id = target_sample_workflow_execution.id

      # Simulate a transient failure (e.g. a dropped DB connection or statement timeout) occurring after a
      # per-sample attachment's blob has already been composed and persisted by compose_and_attach, but
      # before ActiveJob::Continuable's cursor is advanced past it. On resume, the unmodified
      # compose_and_attach method re-processes the same cursor position and calls
      # compose_blob_with_custom_key again for the same deterministic key. This previously raised
      # ActiveRecord::RecordNotUnique from inside compose_and_attach itself (matching the production trace
      # through SamplesheetPreparationHelper#compose_and_attach), rather than from the attachment insert
      # that triggered the original failure.
      failed_once = false
      samples_workflow_execution_save_interceptor = Module.new do
        # ActiveStorage::Attached::Many#attach calls record.save (not save!) on the persisted
        # attachable, so the interception must target save directly.
        define_method(:save) do |*args, **kwargs|
          if !failed_once && id.to_s == target_id.to_s
            failed_once = true
            raise ActiveRecord::StatementInvalid, "Simulated transient attach failure"
          end

          super(*args, **kwargs)
        end
      end
      # Left prepended for the rest of the process; harmless no-op passthrough once failed_once is true.
      SamplesWorkflowExecution.prepend(samples_workflow_execution_save_interceptor)

      assert_performed_jobs(0, only: WorkflowExecutionPreparationJob)

      perform_enqueued_jobs(only: WorkflowExecutionPreparationJob) do
        WorkflowExecutionPreparationJob.perform_later(@workflow_execution)
      end
      @workflow_execution.reload

      # ActiveJob::Continuable automatically retries the job once it has made progress and is
      # interrupted by an error, so the simulated failure above causes this job to run twice.
      assert_performed_jobs(2, only: WorkflowExecutionPreparationJob)
      assert_equal "prepared", @workflow_execution.state
      assert_equal 2, @workflow_execution.samples_workflow_executions.sort_by(&:id)[0].inputs.size # rubocop:disable Style/RedundantSort
      assert_equal 2, @workflow_execution.samples_workflow_executions.sort_by(&:id)[1].inputs.size # rubocop:disable Style/RedundantSort
      assert_equal 2, @workflow_execution.samples_workflow_executions.sort_by(&:id)[2].inputs.size # rubocop:disable Style/RedundantSort
    end

    test "should return false since chosen pipeline is not executable" do
      @workflow_execution = workflow_executions(:irida_next_example_non_executable)

      assert @workflow_execution.initial?

      assert_no_difference -> { ActiveStorage::Attachment.count } do
        perform_enqueued_jobs(only: WorkflowExecutionPreparationJob) do
          WorkflowExecutionPreparationJob.perform_later(@workflow_execution)
        end
        @workflow_execution.reload
      end

      assert_equal "error", @workflow_execution.state
      assert @workflow_execution.cleaned
    end
  end
end

# frozen_string_literal: true

require "csv"
require "tempfile"

module WorkflowExecutions
  # Queues the workflow execution submission job
  class WorkflowExecutionPreparationJob < WorkflowExecutionJob
    include ActiveJob::Continuable
    include BlobHelper
    include SamplesheetPreparationHelper

    queue_as :default
    queue_with_priority 20

    def perform(workflow_execution)
      @workflow_execution = workflow_execution
      # User signaled to cancel
      return if @workflow_execution.canceling? || @workflow_execution.canceled?

      step :initial_validation
      step :pipeline_validation
      step :build_run_directory
      step :copy_attachments_to_run_dir, start: [ 0, 0 ]
      step :create_samplesheet_blob
      step :attach_samplesheet_blob
      step :update_state_step
      step :queue_next_job
    end

    private

    def initial_validation
      return if validate_initial_state(@workflow_execution, [ :initial ], validate_run_id: false)

      update_state(:error)
    end

    def pipeline_validation
      return if @workflow_execution.state.to_sym == :error

      # confirm pipeline found
      return true if @workflow_execution.workflow&.executable?

      update_state(:error, cleaned_value: true)
      false
    end

    def build_run_directory
      return if @workflow_execution.state.to_sym == :error

      @workflow_execution.blob_run_directory = generate_run_directory
      @workflow_execution.save
    end

    def copy_attachments_to_run_dir(step)
      return if @workflow_execution.state.to_sym == :error

      execute_copy_step(@workflow_execution, step)
    end

    # Builds the samplesheet.csv content and creates (or, on retry, reuses) its backing Blob. This step
    # intentionally only creates the blob; it does not attach it to the workflow_execution (see
    # attach_samplesheet_blob) so that the two distinct effects - a storage-service upload and a database
    # attach - each have their own idempotent, independently-retryable step.
    #
    # The blob is built and uploaded to the storage service BEFORE being saved to the database (unlike
    # ActiveStorage::Blob.create_and_upload!, which saves first). This way, if the upload itself fails
    # partway through (e.g. a transient network error), no Blob row is left behind, and a retry can safely
    # rebuild and upload from scratch rather than needing to reuse a half-finished blob. If a previous
    # attempt already fully created the blob at this deterministic key (e.g. because the later
    # attach_samplesheet_blob step failed and this step is being retried), we skip straight past it instead
    # of raising ActiveRecord::RecordNotUnique on index_active_storage_blobs_on_key.
    def create_samplesheet_blob
      return if @workflow_execution.state.to_sym == :error
      return if ActiveStorage::Blob.exists?(key: samplesheet_blob_key)

      samplesheet_rows = process_samples_workflow_executions(@workflow_execution)
      samplesheet_io = samplesheet_file(@workflow_execution.workflow.samplesheet_headers, samplesheet_rows)

      blob = ActiveStorage::Blob.build_after_unfurling(
        key: samplesheet_blob_key,
        io: samplesheet_io,
        filename: "samplesheet.csv"
      )
      blob.upload_without_unfurling(samplesheet_io)
      blob.save!
    end

    # Attaches the samplesheet blob created by create_samplesheet_blob and records its path (along with the
    # output directory path) on workflow_params. Both effects are DB-only, so they're wrapped in a
    # transaction to keep them atomic: either the blob ends up attached and workflow_params reflects it, or
    # neither does, which keeps the step safely retryable in its entirety.
    def attach_samplesheet_blob
      return if @workflow_execution.state.to_sym == :error

      blob = ActiveStorage::Blob.find_by!(key: samplesheet_blob_key)

      @workflow_execution.transaction do
        @workflow_execution.inputs.attach(blob)

        @workflow_execution.workflow_params = @workflow_execution.workflow_params.merge(
          {
            input: blob_key_to_service_path(samplesheet_blob_key),
            outdir: blob_key_to_service_path(generate_input_key(
                                               run_dir: @workflow_execution.blob_run_directory,
                                               filename: "output",
                                               prefix: ""
                                             ), directory: true)
          }
        )

        @workflow_execution.save!
      end
    end

    def samplesheet_blob_key
      generate_input_key(run_dir: @workflow_execution.blob_run_directory, filename: "samplesheet.csv", prefix: "")
    end

    def queue_next_job
      if @workflow_execution.state.to_sym == :error
        WorkflowExecutionCleanupJob.perform_later(@workflow_execution.reload)
      else
        WorkflowExecutionSubmissionJob.perform_later(@workflow_execution.reload)
      end
    end

    def update_state_step
      return if @workflow_execution.state.to_sym == :error

      update_state(:prepared)
    end

    def process_samples_workflow_executions(workflow_execution)
      # This function could theoretically generate a lot of garbage blobs if it fails midway through.
      # We could use a 2D cursor array, but after each step a database write is needed to update the samplesheet_rows.
      # Even if the job fails so a restart occurs and extra blobs are generated, they will be cleaned up by the cleanup
      # job and as such are temporary bloat that is unlikely to create more blobs than an single extra workflow
      # execution being run simultaneously.
      samplesheet_headers = workflow_execution.workflow.samplesheet_headers
      samplesheet_rows = []
      workflow_execution.samples_workflow_executions.each do |sample_workflow_execution|
        attachments = parse_attachments_from_samplesheet(sample_workflow_execution.samplesheet_params)
        samplesheet_params = sample_workflow_execution.samplesheet_params.clone

        attachments.each do |key, attachment|
          samplesheet_params[key] = generate_blob_key(attachment, workflow_execution.blob_run_directory)
        end

        samplesheet_rows << samplesheet_headers.map { |header| samplesheet_params[header] }
      end

      samplesheet_rows
    end

    def samplesheet_file(samplesheet_headers, samplesheet_rows)
      Tempfile.create([ "samplesheet", ".csv" ]).tap do |file|
        CSV.open(file, "wb") do |csv|
          csv << samplesheet_headers

          samplesheet_rows.each do |samplesheet_row|
            csv << samplesheet_row
          end
        end
      end
    end
  end
end

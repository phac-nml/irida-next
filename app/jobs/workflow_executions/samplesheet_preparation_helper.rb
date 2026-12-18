# frozen_string_literal: true

require "csv"
require "tempfile"

module WorkflowExecutions
  # functions to simplify steps in WorkflowExecutionPreparationJob for building the samplesheet and copying attachments
  module SamplesheetPreparationHelper # rubocop:disable Metrics/ModuleLength
    include BlobHelper

    def execute_copy_step(workflow_execution, step2d) # rubocop:disable Metrics/AbcSize,Metrics/CyclomaticComplexity
      start_x = step2d.cursor[0] # x axis (outer loop)

      # iterate over sample_workflow_executions using cursor x axis to index starting point
      workflow_execution.samples_workflow_executions.find_each.with_index do |sample_workflow_execution, index_x|
        next if index_x < start_x

        start_y = step2d.cursor[1] # y axis (inner loop)

        attachment_list = map_attachment_list(sample_workflow_execution)

        # iterate over attachments using cursor y axis to index starting point
        attachment_list.sort_by(&:id)&.[](start_y..)&.each&.with_index(start_y) do |attachment, index_y| # rubocop:disable Style/SafeNavigationChainLength
          compose_and_attach(attachment, sample_workflow_execution, workflow_execution.blob_run_directory)

          step2d.set! [ index_x, index_y + 1 ] # increment inner loop
        end

        step2d.set! [ index_x + 1, 0 ] # increment outer loop
      end

      copy_workflow_execution_attachments(workflow_execution)
    end

    def execute_processing_step(workflow_execution) # rubocop:disable Metrics/MethodLength
      samplesheet_rows = process_samples_workflow_executions(workflow_execution)

      # persist samplesheet in run dir
      samplesheet_key = generate_input_key(
        run_dir: workflow_execution.blob_run_directory,
        filename: "samplesheet.csv",
        prefix: ""
      )

      attach_samplesheet(workflow_execution, samplesheet_key, samplesheet_rows)

      workflow_execution.workflow_params = workflow_execution.workflow_params.merge(
        {
          input: blob_key_to_service_path(samplesheet_key),
          outdir: blob_key_to_service_path(generate_input_key(
                                             run_dir: workflow_execution.blob_run_directory,
                                             filename: "output",
                                             prefix: ""
                                           ), directory: true)
        }
      )

      workflow_execution.save
    end

    private

    # Idempotent: if a blob with this key was already created by a previous attempt (e.g. a job retry after
    # the attachment record failed to save, or after a transient failure during upload) reuse it instead of
    # attaching a new `io:` upload, which would otherwise raise ActiveRecord::RecordNotUnique on
    # index_active_storage_blobs_on_key. Attaching the existing blob still creates the missing
    # ActiveStorage::Attachment join record if one isn't already present. GoodJob retries re-enqueue the
    # same job sequentially rather than running it concurrently with itself, so there is no concurrent
    # duplicate execution to guard against here.
    def attach_samplesheet(workflow_execution, samplesheet_key, samplesheet_rows)
      existing_blob = ActiveStorage::Blob.find_by(key: samplesheet_key)

      if existing_blob
        workflow_execution.inputs.attach(existing_blob)
      else
        workflow_execution.inputs.attach(
          io: samplesheet_file(
            workflow_execution.workflow.samplesheet_headers,
            samplesheet_rows
          ),
          key: samplesheet_key,
          filename: "samplesheet.csv"
        )
      end
    end

    def copy_workflow_execution_attachments(workflow_execution)
      workflow_execution.workflow_params.each do |key, value|
        gid = GlobalID.parse(value)
        next unless gid && gid.model_class == Attachment

        attachment = GlobalID.find(gid)
        attachment_key = generate_attachment_key(attachment, workflow_execution.blob_run_directory)
        blob = compose_blob_with_custom_key(attachment.file, attachment_key)
        workflow_execution.workflow_params[key] = blob_key_to_service_path(blob.key)
      end
    end

    def map_attachment_list(sample_workflow_execution)
      parse_attachments_from_samplesheet(sample_workflow_execution.samplesheet_params).map do |_key, value|
        value
      end
    end

    def compose_and_attach(attachment, attachable, blob_run_directory)
      key = generate_attachment_key(attachment, blob_run_directory)
      blob = compose_blob_with_custom_key(attachment.file, key)

      attachable.inputs.attach(blob.signed_id)
    end

    def parse_attachments_from_samplesheet(samplesheet)
      attachments = {}
      # loop through samplesheet_params to fetch attachments
      # probably stored as `gid://irida/Attachment/1234`
      samplesheet.each do |key, value|
        gid = GlobalID.parse(value)
        next unless gid && gid.model_class == Attachment

        attachments[key] = GlobalID.find(gid)
      end
      attachments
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

    def generate_blob_key(attachment, blob_run_directory)
      blob_key_to_service_path(generate_attachment_key(attachment, blob_run_directory))
    end

    def generate_attachment_key(attachment, blob_run_directory)
      generate_input_key(
        run_dir: blob_run_directory,
        filename: attachment.filename,
        prefix: format("input/%<attachable_type>s_%<attachable_id>s/",
                       attachable_type: attachment.attachable_type,
                       attachable_id: attachment.attachable_id)
      )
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

# frozen_string_literal: true

module AutomatedWorkflowExecutions
  # Service used to Launch an AutomatedWorkflowExecution
  class LaunchService < BaseService
    class LaunchError < StandardError
    end
    attr_accessor :automated_workflow_execution, :sample, :pe_attachment_pair, :workflow

    def initialize(automated_workflow_execution, sample, pe_attachment_pair, user = nil, params = {})
      super(user, params)
      @automated_workflow_execution = automated_workflow_execution
      @sample = sample
      @pe_attachment_pair = pe_attachment_pair
      @workflow = @automated_workflow_execution.workflow
    end

    def execute
      return false unless @workflow.automatable?

      authorize! @automated_workflow_execution.namespace, to: :submit_workflow?

      workflow_execution = WorkflowExecutions::CreateService.new(@current_user, workflow_execution_params).execute
      log_launch_failure(workflow_execution) if workflow_execution && !workflow_execution.persisted?

      workflow_execution
    end

    private

    def log_launch_failure(workflow_execution)
      Rails.logger.warn(
        "Automated workflow execution #{@automated_workflow_execution.id} failed to launch for sample " \
        "#{@sample.puid}: #{workflow_execution.errors.full_messages.to_sentence}"
      )
    end

    def workflow_execution_params # rubocop:disable Metrics/MethodLength
      {
        name:,
        metadata: @automated_workflow_execution.metadata,
        workflow_params: @automated_workflow_execution.workflow_params,
        email_notification: @automated_workflow_execution.email_notification?,
        update_samples: @automated_workflow_execution.update_samples?,
        namespace_id: @automated_workflow_execution.namespace.id,
        samples_workflow_executions_attributes: [
          {
            sample_id: @sample.id,
            samplesheet_params: {
              sample: @sample.puid,
              **(@workflow.samplesheet_headers.include?("sample_name") ? { sample_name: @sample.name } : {}),
              fastq_1: @pe_attachment_pair["forward"].to_global_id, # rubocop:disable Naming/VariableNumber
              fastq_2: @pe_attachment_pair["reverse"].to_global_id # rubocop:disable Naming/VariableNumber
            }
          }
        ]
      }.with_indifferent_access
    end

    def name
      if @automated_workflow_execution.name.blank?
        "#{@sample.name} (#{@sample.puid})"
      else
        [ @automated_workflow_execution.name, @sample.name, "(#{@sample.puid})" ].join(" ")
      end
    end
  end
end

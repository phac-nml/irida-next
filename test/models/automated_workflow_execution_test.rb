# frozen_string_literal: true

require "test_helper"

class AutomatedWorkflowExecutionTest < ActiveSupport::TestCase
  def setup
    @valid_automated_workflow_execution =
      automated_workflow_executions(:valid_automated_workflow_execution)
    @invalid_metadata_automated_workflow_execution = AutomatedWorkflowExecution.new(
      namespace_id: namespaces_project_namespaces(:project1_namespace).id,
      created_by_id: users(:john_doe).id,
      metadata: {
        pipeline_id: "phac-nml/iridanextexample",
        'missing a param here': "invalid"
      },
      workflow_params: { assembler: "stub" },
      email_notification: true,
      update_samples: false
    )
  end

  test "valid automated workflow execution" do
    assert @valid_automated_workflow_execution.valid?
    assert_not_nil @valid_automated_workflow_execution.name
  end

  test "valid automated workflow execution without name as it is optional" do
    @valid_automated_workflow_execution.name = ""
    assert @valid_automated_workflow_execution.valid?
  end

  test "invalid metadata" do
    assert_not @invalid_metadata_automated_workflow_execution.valid?
    assert_not_nil @invalid_metadata_automated_workflow_execution.errors[:metadata]
    assert_equal(
      [ "Metadata object at root is missing required properties: workflow_version" ],
      @invalid_metadata_automated_workflow_execution.errors.full_messages
    )
  end

  test "blank metadata is reported without looking up the workflow" do
    @valid_automated_workflow_execution.metadata = {}
    @valid_automated_workflow_execution.expects(:workflow).never

    assert_not @valid_automated_workflow_execution.valid?
    assert @valid_automated_workflow_execution.errors.added?(:metadata, :blank)
  end

  test "validate_namespace_type" do
    @valid_automated_workflow_execution.send(:validate_namespace_type)
    assert_not @valid_automated_workflow_execution.errors.full_messages.any?

    new_automated_we = AutomatedWorkflowExecution.new(namespace: namespaces_user_namespaces(:john_doe_namespace))
    new_automated_we.send(:validate_namespace_type)

    assert new_automated_we.errors.full_messages.any?
  end

  test "invalid when a required workflow param is blank" do
    workflow = @valid_automated_workflow_execution.workflow
    definitions = workflow.workflow_params.deep_dup
    definitions[:input_output_options][:properties][:reference] = { type: "string", required: true }
    workflow.stubs(:workflow_params).returns(definitions)
    @valid_automated_workflow_execution.stubs(:workflow).returns(workflow)

    @valid_automated_workflow_execution.workflow_params = { reference: "" }
    assert_not @valid_automated_workflow_execution.valid?
    assert_includes @valid_automated_workflow_execution.errors[:base],
                    I18n.t("workflow_executions.create.required_workflow_param_blank", property: :reference)

    @valid_automated_workflow_execution.workflow_params = { reference: "gid://irida/Attachment/1" }
    assert @valid_automated_workflow_execution.valid?
  end
end

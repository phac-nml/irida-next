# frozen_string_literal: true

require "test_helper"

module WorkflowExecutions
  class SubmissionsTest < ActionDispatch::IntegrationTest
    setup do
      sign_in users(:john_doe)
      @group = groups(:group_one)

      @workflows_without_error = [ "Calculate Age 1.1.0 Calculates the age between two dates.",
                                  "phac-nml/gasclustering 0.4.2 Genomic Address Service Clustering Workflow",
                                  "phac-nml/iridanextexample 1.0.3 IRIDA Next Example Pipeline",
                                  "phac-nml/iridanextexample 1.0.2 IRIDA Next Example Pipeline",
                                  "phac-nml/iridanextexample 1.0.1 IRIDA Next Example Pipeline",
                                  "phac-nml/snvphylnfc 2.4.0 SNVPhyl nf-core pipeline" ]
    end

    test "can view pipeline launch dialog with role >= Analyst at group level" do
      group = groups(:group_sixteen)
      user = users(:james_doe)
      sign_in user
      get pipeline_selection_workflow_executions_submissions_path(group, sample_count: 2, format: :turbo_stream)
      assert_response :success

      assert_select "h1", I18n.t("workflow_executions.submissions.pipeline_selection.title", locale: user.locale)
      assert_workflow_order(@workflows_without_error)
      # no disabled buttons or Unavailable divider
      assert_select 'button[aria-disabled="true"]', count: 0
      assert_select "span", text: I18n.t("workflow_executions.submissions.pipeline_selection.unavailable"), count: 0
    end

    test "pipeline selection request with minimum samples error" do
      disabled_button_text = "phac-nml/iridanextexample 1.0.3 IRIDA Next Example Pipeline #{I18n.t(
        'shared.workflow_executions.sample_limits.min_samples_required', min_samples: 2
      )}"
      get pipeline_selection_workflow_executions_submissions_path(@group, sample_count: 1, format: :turbo_stream)
      assert_response :success
      assert_select "h1", I18n.t("workflow_executions.submissions.pipeline_selection.title")

      assert_workflow_order(workflows_with_error(disabled_button_text))
      assert_select 'button[aria-disabled="true"]', disabled_button_text
    end

    test "pipeline selection request with maximum samples error" do
      disabled_button_text = "phac-nml/iridanextexample 1.0.3 IRIDA Next Example Pipeline #{I18n.t(
        'shared.workflow_executions.sample_limits.max_samples_exceeded', max_samples: 2
      )}"
      get pipeline_selection_workflow_executions_submissions_path(@group, sample_count: 100, format: :turbo_stream)
      assert_response :success
      assert_select "h1", I18n.t("workflow_executions.submissions.pipeline_selection.title")

      assert_workflow_order(workflows_with_error(disabled_button_text))
      assert_select 'button[aria-disabled="true"]', disabled_button_text
    end

    test "can view pipeline launch dialog through group link" do
      project = projects(:user29_project1)
      sign_in users(:user30)
      get pipeline_selection_workflow_executions_submissions_path(project, sample_count: 2, format: :turbo_stream)
      assert_response :success

      assert_select "h1", I18n.t("workflow_executions.submissions.pipeline_selection.title")

      assert_workflow_order(@workflows_without_error)
      # no disabled buttons or Unavailable divider
      assert_select 'button[aria-disabled="true"]', count: 0
      assert_select "span", text: I18n.t("workflow_executions.submissions.pipeline_selection.unavailable"), count: 0
    end

    test "launch pipeline button in project samples page with role >= Analyst" do
      sign_in users(:michelle_doe)
      get namespace_project_samples_url(groups(:group_one), projects(:project1))

      assert_select "button", text: I18n.t(:'projects.samples.index.workflows.button_sr')
    end

    test "no launch pipeline button in project samples page with Guest role" do
      sign_in users(:ryan_doe)
      get namespace_project_samples_url(groups(:group_one), projects(:project1))

      assert_select "button", text: I18n.t(:'projects.samples.index.workflows.button_sr'), count: 0
    end

    test "no launch pipeline button in project with no samples" do
      sign_in users(:empty_doe)

      get namespace_project_samples_url(namespace_id: groups(:empty_group).path,
                                        project_id: projects(:empty_project).path)

      assert_select "button", text: I18n.t(:'projects.samples.index.workflows.button_sr'), count: 0
    end

    test "launch pipeline button in group samples page with role >= Analyst" do
      group = groups(:group_sixteen)
      user = users(:james_doe)
      sign_in user

      get group_samples_url(group)

      assert_select "button", text: I18n.t(:'projects.samples.index.workflows.button_sr', locale: user.locale)
    end

    test "no launch pipeline button in group samples page with Guest" do
      sign_in users(:ryan_doe)

      get group_samples_url(groups(:group_one))

      assert_select "button", text: I18n.t(:'projects.samples.index.workflows.button_sr'), count: 0
    end

    test "no launch pipeline button in group with no samples" do
      login_as users(:empty_doe)

      get group_samples_url(groups(:empty_group))

      assert_select "button", text: I18n.t(:'projects.samples.index.workflows.button_sr'), count: 0
    end

    test "can get nextflow samplesheet" do
      sign_in users(:john_doe)
      post workflow_executions_submissions_path(namespace_id: projects(:project1).namespace.id,
                                                pipeline_id: "phac-nml/snvphylnfc",
                                                workflow_version: "2.4.0",
                                                sample_count: 1, format: :turbo_stream)
      assert_response :success

      assert_select "h1", "phac-nml/snvphylnfc"

      assert_select "label", "#{I18n.t('components.nextflow_component.name.label.required')} *"
      assert_select 'input[id="workflow_execution_name"][type="text"]'
      assert_select "div", I18n.t("components.nextflow_component.loading_samplesheet.one")
      assert_select "span", I18n.t(:'components.nextflow.verifying_update_samples')
      assert_select "label", I18n.t(:'components.nextflow.email_notification')
      assert_select "label", I18n.t(:"components.nextflow.shared_with.#{projects(:project1).namespace.type.downcase}")
      assert_select "select#field-metadata_1" do
        assert_select "option", count: 4
        assert_select 'option[value=""]', label: " "
        assert_select 'option[value="metadata_1"][selected]', text: "metadata_1 (default)"
        assert_select 'option[value="metadatafield1"]', text: "metadatafield1"
        assert_select 'option[value="metadatafield2"]', text: "metadatafield2"
      end
    end

    test "role analyst cannot update samples" do
      sign_in users(:michelle_doe)

      post_samplesheet(namespace: projects(:project1).namespace, sample_ids: [ samples(:sample1).id ])

      assert_response :success

      assert_includes response.body, 'data-allowed-to-update-samples="false"'
    end

    test "role analyst cannot update samples for a shared project" do
      sign_in users(:subgroup_sample_actions_doe)

      post_samplesheet(namespace: projects(:projectSharedGroupSampleActionsAnalyst).namespace,
                       sample_ids: [ samples(:sample71).id ])

      assert_response :success

      assert_includes response.body, 'data-allowed-to-update-samples="false"'
    end

    test "role maintainer can update samples" do
      sign_in users(:john_doe)

      post_samplesheet(namespace: projects(:project1).namespace, sample_ids: [ samples(:sample1).id ])

      assert_response :success

      assert_includes response.body, 'data-allowed-to-update-samples="true"'
    end

    test "samplesheet only includes samples belonging to the namespace" do
      post_samplesheet(namespace: projects(:project1).namespace,
                       sample_ids: [ samples(:sample1).id, samples(:sample61).id ])

      assert_response :success
      assert_includes response.body, samples(:sample1).puid
      assert_not_includes response.body, samples(:sample61).puid
    end

    test "samplesheet requires permission to submit workflows in the namespace" do
      sign_in users(:ryan_doe)

      post_samplesheet(namespace: projects(:project1).namespace, sample_ids: [ samples(:sample1).id ])

      assert_response :unauthorized
    end

    test "samplesheet for an unknown pipeline" do
      post_samplesheet(namespace: projects(:project1).namespace, sample_ids: [ samples(:sample1).id ],
                       pipeline_id: "unknown/pipeline")

      assert_response :not_found
    end

    test "samplesheet for a non-executable pipeline" do
      post_samplesheet(namespace: projects(:project1).namespace, sample_ids: [ samples(:sample1).id ],
                       workflow_version: "1.0.0")

      assert_response :not_found
    end

    test "samplesheet for a pipeline without a samplesheet schema" do
      pipeline = Irida::Pipeline.new("phac-nml/test", { "name" => "Test Pipeline" }, { "name" => "1.0.0" },
                                     nil, nil)
      Irida::Pipelines.instance.stubs(:find_pipeline_by).returns(pipeline)

      post_samplesheet(namespace: projects(:project1).namespace, sample_ids: [ samples(:sample1).id ])

      assert_response :not_found
    end

    test "group samplesheet includes samples shared with the group" do
      sign_in users(:subgroup_sample_actions_doe)

      post_samplesheet(namespace: groups(:subgroup_sample_actions), sample_ids: [ samples(:sample71).id,
                                                                                 samples(:sample1).id ])

      assert_response :success
      assert_includes response.body, samples(:sample71).puid
      assert_not_includes response.body, samples(:sample1).puid
    end

    private

    def post_samplesheet(namespace:, sample_ids:, pipeline_id: "phac-nml/iridanextexample", workflow_version: "1.0.2")
      post samplesheet_workflow_executions_submissions_path(format: :turbo_stream),
           params: { namespace_id: namespace.id, pipeline_id:, workflow_version:, sample_ids: }
    end

    def assert_workflow_order(expected_items)
      assert_select "li", expected_items.length do |items|
        expected_items.each_with_index do |expected_text, index|
          assert_equal expected_text, items[index].text.squish
        end
      end
    end

    def workflows_with_error(disabled_button_text)
      [ "Calculate Age 1.1.0 Calculates the age between two dates.",
       "phac-nml/gasclustering 0.4.2 Genomic Address Service Clustering Workflow",
       "phac-nml/iridanextexample 1.0.2 IRIDA Next Example Pipeline",
       "phac-nml/iridanextexample 1.0.1 IRIDA Next Example Pipeline",
       "phac-nml/snvphylnfc 2.4.0 SNVPhyl nf-core pipeline",
       I18n.t("workflow_executions.submissions.pipeline_selection.unavailable"),
       disabled_button_text ]
    end
  end
end

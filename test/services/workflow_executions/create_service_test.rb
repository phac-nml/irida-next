# frozen_string_literal: true

require "active_storage_test_case"
require "test_helper"
require "webmock/minitest"

module WorkflowExecutions
  class CreateServiceTest < ActiveStorageTestCase
    include ActionDispatch::TestProcess::FixtureFile

    def setup
      @user = users(:john_doe)
      @project = projects(:project1)
      @sample = samples(:sample1)
      @attachment = attachments(:attachment1)
      @samples_workflow_executions_attributes = {
        '0': {
          sample_id: @sample.id,
          samplesheet_params: {
            sample: @sample.puid,
            fastq_1: @attachment.to_global_id # rubocop:disable Naming/VariableNumber
          }
        }
      }
    end

    def create_test_attachment(sample)
      Attachment.create!(
        attachable: sample,
        file: fixture_file_upload("test_file.fastq", "text/plain"),
        metadata: { "format" => "fastq", "compression" => "none" }
      )
    end

    test "test create new workflow execution" do
      workflow_params1 = {
        metadata:
          { pipeline_id: "phac-nml/iridanextexample",
            workflow_version: "1.0.2" },
        submitter_id: @user.id,
        namespace_id: @project.namespace.id,
        samples_workflow_executions_attributes: @samples_workflow_executions_attributes,
        name: "New Workflow Execution 2"
      }

      workflow_params2 = {
        metadata:
          { pipeline_id: "phac-nml/iridanextexample",
            workflow_version: "1.0.2" },
        submitter_id: @user.id,
        namespace_id: @project.namespace.id,
        samples_workflow_executions_attributes: @samples_workflow_executions_attributes,
        name: "New Workflow Execution 3"
      }

      stub_request(:post, "http://www.example.com/ga4gh/wes/v1/runs")
        .to_return(body: '{ "run_id": "create_run_1" }',
                   headers: { content_type:
                            "application/json" })

      stub_request(:get, "http://www.example.com/ga4gh/wes/v1/runs/create_run_1/status")
        .to_return(body: '{ "run_id": "create_run_1", "state": "COMPLETE" }',
                   headers: { content_type:
                            "application/json" })

      # do not perform completion job as this tests scope does not contain blob storage files
      assert_performed_jobs(3, except: [ WorkflowExecutionCompletionJob, Turbo::Streams::BroadcastStreamJob ]) do
        @workflow_execution = WorkflowExecutions::CreateService.new(@user, workflow_params1).execute
      end

      # don't perform the preparation job as we want to check that the workflow execution is new
      assert_performed_jobs(0, except: [ WorkflowExecutionPreparationJob, Turbo::Streams::BroadcastStreamJob ]) do
        @workflow_execution2 = WorkflowExecutions::CreateService.new(@user, workflow_params2).execute
      end

      assert_equal "completing", @workflow_execution.reload.state
      assert_equal "initial", @workflow_execution2.reload.state

      stub_request(:post, "http://www.example.com/ga4gh/wes/v1/runs")
        .to_return(body: '{ "run_id": "create_run_2" }',
                   headers: { content_type:
                            "application/json" })

      stub_request(:get, "http://www.example.com/ga4gh/wes/v1/runs/create_run_2/status")
        .to_return(body: '{ "run_id": "create_run_2", "state": "COMPLETE" }',
                   headers: { content_type:
                            "application/json" })

      perform_enqueued_jobs except: WorkflowExecutionCompletionJob do
        WorkflowExecutionPreparationJob.perform_now(@workflow_execution2)
      end

      assert_equal "completing", @workflow_execution2.reload.state
    end

    test "test create workflow execution invalid min samples" do
      workflow_params1 = {
        metadata:
          { pipeline_id: "phac-nml/iridanextexample",
            workflow_version: "1.0.3" },
        submitter_id: @user.id,
        namespace_id: @project.namespace.id,
        samples_workflow_executions_attributes: @samples_workflow_executions_attributes,
        name: "New Workflow Execution 2"
      }

      @workflow_execution = WorkflowExecutions::CreateService.new(@user, workflow_params1).execute

      assert @workflow_execution.errors[:base].include?(
        I18n.t("shared.workflow_executions.sample_limits.min_samples_required",
               min_samples: @workflow_execution.workflow.minimum_samples)
      )
    end

    test "test create workflow execution invalid max samples" do
      sample2 = samples(:sample2)
      sample3 = samples(:sample30)

      samples_workflow_executions_attributes = {
        '0': {
          sample_id: @sample.id,
          samplesheet_params: {
            sample: @sample.puid,
            fastq_1: @attachment.to_global_id # rubocop:disable Naming/VariableNumber
          }
        },
        '1': {
          sample_id: sample2.id,
          samplesheet_params: {
            sample: sample2.puid,
            fastq_1: @attachment.to_global_id # rubocop:disable Naming/VariableNumber
          }
        },
        '2': {
          sample_id: sample3.id,
          samplesheet_params: {
            sample: sample3.puid,
            fastq_1: @attachment.to_global_id # rubocop:disable Naming/VariableNumber
          }
        }
      }

      workflow_params1 = {
        metadata:
          { pipeline_id: "phac-nml/iridanextexample",
            workflow_version: "1.0.3" },
        submitter_id: @user.id,
        namespace_id: @project.namespace.id,
        samples_workflow_executions_attributes: samples_workflow_executions_attributes,
        name: "New Workflow Execution 2"
      }

      @workflow_execution = WorkflowExecutions::CreateService.new(@user, workflow_params1).execute

      assert @workflow_execution.errors[:base].include?(
        I18n.t("shared.workflow_executions.sample_limits.max_samples_exceeded",
               max_samples: @workflow_execution.workflow.maximum_samples)
      )
    end

    test "test create workflow execution completion step" do
      # prep test
      @workflow_execution_completing = workflow_executions(:irida_next_example_completing_a)
      blob_run_directory_a = ActiveStorage::Blob.generate_unique_secure_token
      @workflow_execution_completing.blob_run_directory = blob_run_directory_a
      @workflow_execution_completing.save!

      # create file blobs
      make_and_upload_blob(
        filepath: "test/fixtures/files/blob_outputs/normal/iridanext.output.json",
        blob_run_directory: blob_run_directory_a,
        gzip: true
      )
      make_and_upload_blob(
        filepath: "test/fixtures/files/blob_outputs/normal/summary.txt",
        blob_run_directory: blob_run_directory_a
      )

      stub_request(:get, "http://www.example.com/ga4gh/wes/v1/runs/my_run_id_a/status")
        .to_return(body: '{ "run_id": "create_run_1", "state": "COMPLETE" }',
                   headers: { content_type:
                           "application/json" })

      # start test
      assert_equal "completing", @workflow_execution_completing.state

      assert_performed_jobs 2, only: [ WorkflowExecutionStatusJob, WorkflowExecutionCompletionJob ] do
        WorkflowExecutionStatusJob.perform_later(@workflow_execution_completing)
      end

      assert_equal "completed", @workflow_execution_completing.reload.state
    end

    test "test create workflow execution rejects samples from an inaccessible project" do
      # sample45 belongs to user29_project1, a project @user (john_doe) is not a member of and has no
      # access to. Submitting a workflow execution against @project (which @user can access) while
      # referencing this foreign sample (and its own attachment) must not be allowed to proceed,
      # otherwise the foreign sample's data would be exfiltrated via this workflow execution's run.
      foreign_sample = samples(:sample45)
      foreign_attachment = create_test_attachment(foreign_sample)
      assert_not_predicate Member.effective_access_level(foreign_sample.project.namespace, @user), :positive?

      samples_workflow_executions_attributes = {
        '0': {
          sample_id: foreign_sample.id,
          samplesheet_params: {
            sample: foreign_sample.puid,
            fastq_1: foreign_attachment.to_global_id # rubocop:disable Naming/VariableNumber
          }
        }
      }

      workflow_params = {
        metadata:
          { pipeline_id: "phac-nml/iridanextexample",
            workflow_version: "1.0.2" },
        submitter_id: @user.id,
        namespace_id: @project.namespace.id,
        samples_workflow_executions_attributes: samples_workflow_executions_attributes,
        name: "New Workflow Execution Unauthorized Sample"
      }

      assert_enqueued_jobs(0, except: Turbo::Streams::BroadcastStreamJob) do
        @workflow_execution = WorkflowExecutions::CreateService.new(@user, workflow_params).execute
      end

      assert_not @workflow_execution.persisted?
      assert_empty SamplesWorkflowExecution.where(sample_id: foreign_sample.id)
    end

    test "test create workflow execution from a project succeeds with multiple samples belonging to that project" do
      sample2 = samples(:sample2)
      sample30 = samples(:sample30)
      attachment_sample2 = create_test_attachment(sample2)
      attachment_sample30 = create_test_attachment(sample30)

      samples_workflow_executions_attributes = {
        '0': {
          sample_id: @sample.id,
          samplesheet_params: {
            sample: @sample.puid,
            fastq_1: @attachment.to_global_id # rubocop:disable Naming/VariableNumber
          }
        },
        '1': {
          sample_id: sample2.id,
          samplesheet_params: {
            sample: sample2.puid,
            fastq_1: attachment_sample2.to_global_id # rubocop:disable Naming/VariableNumber
          }
        },
        '2': {
          sample_id: sample30.id,
          samplesheet_params: {
            sample: sample30.puid,
            fastq_1: attachment_sample30.to_global_id # rubocop:disable Naming/VariableNumber
          }
        }
      }

      workflow_params = {
        metadata:
          { pipeline_id: "phac-nml/iridanextexample",
            workflow_version: "1.0.2" },
        submitter_id: @user.id,
        namespace_id: @project.namespace.id,
        samples_workflow_executions_attributes: samples_workflow_executions_attributes,
        name: "New Workflow Execution From Project"
      }

      assert_enqueued_jobs(1, only: WorkflowExecutionPreparationJob) do
        @workflow_execution = WorkflowExecutions::CreateService.new(@user, workflow_params).execute
      end

      assert_empty @workflow_execution.errors
      assert @workflow_execution.persisted?
      assert_equal [ @sample.id, sample2.id, sample30.id ].sort,
                   SamplesWorkflowExecution.where(workflow_execution_id: @workflow_execution.id)
                                           .pluck(:sample_id).sort
    end

    test "test create workflow execution from a group succeeds with samples from the group, " \
         "a linked project, and a linked group project" do
      user = users(:private_ryan)
      group = groups(:group_alpha)

      # sampleAlpha belongs to a project directly under group_alpha, sampleBravo belongs to projectBravo
      # which is linked directly to group_alpha, and sampleCharlie belongs to projectCharlie which is
      # under group_charlie, a group linked to group_alpha. private_ryan (owner of group_alpha) must be
      # able to submit a workflow execution against group_alpha referencing all three.
      sample_alpha = samples(:sampleAlpha)
      sample_bravo = samples(:sampleBravo)
      sample_charlie = samples(:sampleCharlie)
      attachment_alpha = create_test_attachment(sample_alpha)
      attachment_bravo = create_test_attachment(sample_bravo)
      attachment_charlie = create_test_attachment(sample_charlie)

      samples_workflow_executions_attributes = {
        '0': {
          sample_id: sample_alpha.id,
          samplesheet_params: {
            sample: sample_alpha.puid,
            fastq_1: attachment_alpha.to_global_id # rubocop:disable Naming/VariableNumber
          }
        },
        '1': {
          sample_id: sample_bravo.id,
          samplesheet_params: {
            sample: sample_bravo.puid,
            fastq_1: attachment_bravo.to_global_id # rubocop:disable Naming/VariableNumber
          }
        },
        '2': {
          sample_id: sample_charlie.id,
          samplesheet_params: {
            sample: sample_charlie.puid,
            fastq_1: attachment_charlie.to_global_id # rubocop:disable Naming/VariableNumber
          }
        }
      }

      workflow_params = {
        metadata:
          { pipeline_id: "phac-nml/iridanextexample",
            workflow_version: "1.0.2" },
        submitter_id: user.id,
        namespace_id: group.id,
        samples_workflow_executions_attributes: samples_workflow_executions_attributes,
        name: "New Workflow Execution From Group"
      }

      assert_enqueued_jobs(1, only: WorkflowExecutionPreparationJob) do
        @workflow_execution = WorkflowExecutions::CreateService.new(user, workflow_params).execute
      end

      assert_empty @workflow_execution.errors
      assert @workflow_execution.persisted?
      assert_equal [ sample_alpha.id, sample_bravo.id, sample_charlie.id ].sort,
                   SamplesWorkflowExecution.where(workflow_execution_id: @workflow_execution.id)
                                           .pluck(:sample_id).sort
    end

    test "test create new workflow execution with missing required pipeline id" do
      workflow_params = {
        metadata:
          { workflow_version: "1.0.2" },
        workflow_params:
        {
          input: "/blah/samplesheet.csv",
          outdir: "/blah/output"
        },
        submitter_id: @user.id,
        namespace_id: @project.namespace.id,
        samples_workflow_executions_attributes: @samples_workflow_executions_attributes
      }

      @workflow_execution = WorkflowExecutions::CreateService.new(@user, workflow_params).execute

      assert @workflow_execution.errors.full_messages.include?(
        "Metadata object at root is missing required properties: pipeline_id"
      )
      assert_enqueued_jobs(0, except: Turbo::Streams::BroadcastStreamJob)
    end

    test "test create new workflow execution with missing required workflow version" do
      workflow_params = {
        metadata:
          { pipeline_id: "phac-nml/iridanextexample" },
        submitter_id: @user.id,
        namespace_id: @project.namespace.id,
        samples_workflow_executions_attributes: @samples_workflow_executions_attributes
      }

      @workflow_execution = WorkflowExecutions::CreateService.new(@user, workflow_params).execute

      assert @workflow_execution.errors.full_messages
                                .include?("Metadata object at root is missing required properties: workflow_version")
      assert_enqueued_jobs(0, except: Turbo::Streams::BroadcastStreamJob)
    end

    test "test workflow execution canceled" do
      workflow_params = {
        metadata:
          { pipeline_id: "phac-nml/iridanextexample",
            workflow_version: "1.0.2" },
        submitter_id: @user.id,
        namespace_id: @project.namespace.id,
        samples_workflow_executions_attributes: @samples_workflow_executions_attributes,
        name: "New Workflow Execution 4"
      }

      stub_request(:post, "http://www.example.com/ga4gh/wes/v1/runs").to_return(body: '{ "run_id": "create_run_4" }',
                                                                                headers: { content_type:
                                                                                           "application/json" })

      stub_request(:get, "http://www.example.com/ga4gh/wes/v1/runs/create_run_4/status")
        .to_return(body: '{ "run_id": "run123", "state": "CANCELING" }',
                   headers: { content_type:
                            "application/json" })

      @workflow_execution = WorkflowExecutions::CreateService.new(
        @user, workflow_params
      ).execute

      assert_equal "initial", @workflow_execution.state

      perform_enqueued_jobs do
        WorkflowExecutionPreparationJob.perform_now(@workflow_execution)
      end

      assert_equal "canceled", @workflow_execution.reload.state
    end

    test "test workflow execution error" do
      workflow_params = {
        metadata:
          { pipeline_id: "phac-nml/iridanextexample",
            workflow_version: "1.0.2" },
        submitter_id: @user.id,
        namespace_id: @project.namespace.id,
        samples_workflow_executions_attributes: @samples_workflow_executions_attributes,
        name: "New Workflow Execution 5"
      }

      stub_request(:post, "http://www.example.com/ga4gh/wes/v1/runs").to_return(body: '{ "run_id": "create_run_5" }',
                                                                                headers: { content_type:
                                                                                           "application/json" })

      stub_request(:get, "http://www.example.com/ga4gh/wes/v1/runs/create_run_5/status")
        .to_return(body: '{ "run_id": "create_run_5", "state": "EXECUTOR_ERROR" }',
                   headers: { content_type:
                            "application/json" })

      stub_request(:get, "http://www.example.com/ga4gh/wes/v1/runs/create_run_5")
        .to_return(body: '{ "run_id": "create_run_5", "state": "EXECUTOR_ERROR" }',
                   headers: { content_type:
                            "application/json" })

      @workflow_execution = WorkflowExecutions::CreateService.new(
        @user, workflow_params
      ).execute

      assert_equal "initial", @workflow_execution.state

      perform_enqueued_jobs do
        WorkflowExecutionPreparationJob.perform_now(@workflow_execution)
      end

      assert_equal "error", @workflow_execution.reload.state
    end

    test "test create new workflow execution sanitizes params" do
      workflow_params = {
        metadata:
          { pipeline_id: "phac-nml/iridanextexample",
            workflow_version: "1.0.2" },
        workflow_params:
        {
          assembler: "",
          project_name: "assembly",
          random_seed: "0",
          config_profile_name: "evil",
          malicious_param: "injected",
          input: "gid://irida/Attachment/1"
        },
        submitter_id: @user.id,
        namespace_id: @project.namespace.id,
        samples_workflow_executions_attributes: @samples_workflow_executions_attributes,
        name: "New Workflow Execution 6"
      }

      @workflow_execution = WorkflowExecutions::CreateService.new(@user, workflow_params).execute

      assert_equal "", @workflow_execution.workflow_params["assembler"]
      assert_equal "assembly", @workflow_execution.workflow_params["project_name"]
      assert_equal 0, @workflow_execution.workflow_params["random_seed"]
      assert_not @workflow_execution.workflow_params.key?("config_profile_name")
      assert_not @workflow_execution.workflow_params.key?("malicious_param")
      assert_not @workflow_execution.workflow_params.key?("input")
      expected_tags = { createdBy: @user.email, namespaceId: @workflow_execution.namespace.puid,
                        samplesCount: @workflow_execution.samples_workflow_executions.size.to_s }
      assert_equal expected_tags, @workflow_execution.tags.transform_keys(&:to_sym)
      assert_enqueued_jobs(1, except: Turbo::Streams::BroadcastStreamJob)
    end

    test "sanitized_workflow_params retains overridden default for a hidden property" do
      # the "calculate-age" pipeline overrides the (otherwise visible) "transformation" param to be
      # hidden with a new default of "age", which must survive sanitization even though it's hidden
      workflow_params = {
        metadata:
          { pipeline_id: "phac-nml/metadatatransformation#calculate-age",
            workflow_version: "1.1.0" },
        workflow_params:
        {
          age_header: "calculated_age",
          metadata_1_header: "dob",
          transformation: "malicious-value",
          config_profile_name: "evil",
          malicious_param: "injected",
          input: "gid://irida/Attachment/1"
        },
        submitter_id: @user.id,
        namespace_id: @project.namespace.id,
        samples_workflow_executions_attributes: @samples_workflow_executions_attributes,
        name: "New Workflow Execution 7"
      }

      @workflow_execution = WorkflowExecutions::CreateService.new(@user, workflow_params).execute

      assert_equal "calculated_age", @workflow_execution.workflow_params["age_header"]
      assert_equal "dob", @workflow_execution.workflow_params["metadata_1_header"]
      assert_equal "age", @workflow_execution.workflow_params["transformation"]
      assert_not @workflow_execution.workflow_params.key?("config_profile_name")
      assert_not @workflow_execution.workflow_params.key?("malicious_param")
      assert_not @workflow_execution.workflow_params.key?("input")
      assert_enqueued_jobs(1, except: Turbo::Streams::BroadcastStreamJob)
    end

    test "test create new workflow execution omits blank optional numeric params" do
      workflow_params = {
        metadata: { pipeline_id: "phac-nml/iridanextexample", workflow_version: "1.0.2" },
        workflow_params: { project_name: "assembly", random_seed: "" },
        submitter_id: @user.id,
        namespace_id: @project.namespace.id,
        samples_workflow_executions_attributes: @samples_workflow_executions_attributes,
        name: "Blank optional numeric param"
      }

      @workflow_execution = WorkflowExecutions::CreateService.new(@user, workflow_params).execute

      assert @workflow_execution.persisted?
      assert_not @workflow_execution.workflow_params.key?("random_seed")
    end

    test "test create new workflow execution with workflow name" do
      test_name = "test_workflow"
      workflow_params = {
        metadata:
          { pipeline_id: "phac-nml/iridanextexample",
            workflow_version: "1.0.2" },
        submitter_id: @user.id,
        namespace_id: @project.namespace.id,
        name: test_name,
        samples_workflow_executions_attributes: @samples_workflow_executions_attributes
      }

      @workflow_execution = WorkflowExecutions::CreateService.new(@user, workflow_params).execute

      @workflow_execution.create_logidze_snapshot!

      assert "initial", @workflow_execution.state
      assert_equal 1, @workflow_execution.log_data.version
      assert_equal 1, @workflow_execution.log_data.size

      assert_equal test_name, @workflow_execution.name
      expected_tags = { createdBy: @user.email, namespaceId: @workflow_execution.namespace.puid,
                        samplesCount: @workflow_execution.samples_workflow_executions.size.to_s }
      assert_equal expected_tags, @workflow_execution.tags.transform_keys(&:to_sym)
      assert_enqueued_jobs(1, except: Turbo::Streams::BroadcastStreamJob)
    end

    test "test create new workflow execution autoset params" do
      test_name = "test_workflow"
      workflow_params = {
        metadata:
          { pipeline_id: "phac-nml/iridanextexample",
            workflow_version: "1.0.2" },
        submitter_id: @user.id,
        namespace_id: @project.namespace.id,
        name: test_name,
        samples_workflow_executions_attributes: @samples_workflow_executions_attributes
      }

      @workflow_execution = WorkflowExecutions::CreateService.new(@user, workflow_params).execute

      puts @workflow_execution.errors.full_messages.to_sentence

      assert_not_nil @workflow_execution.workflow_type
      assert_not_nil @workflow_execution.workflow_type_version
      assert_not_nil @workflow_execution.workflow_engine
      assert_not_nil @workflow_execution.workflow_engine_version
      assert_not_nil @workflow_execution.workflow_url
      assert_not_nil @workflow_execution.workflow_engine_parameters

      workflow = Irida::Pipelines.instance.find_pipeline_by("phac-nml/iridanextexample", "1.0.2")
      assert_equal workflow.type, @workflow_execution.workflow_type
      assert_equal workflow.type_version, @workflow_execution.workflow_type_version
      assert_equal workflow.engine, @workflow_execution.workflow_engine
      assert_equal workflow.engine_version, @workflow_execution.workflow_engine_version
      assert_equal workflow.url, @workflow_execution.workflow_url
      assert_equal workflow.version, @workflow_execution.workflow_engine_parameters["-r"]

      @workflow_execution.create_logidze_snapshot!

      assert "initial", @workflow_execution.state
      assert_equal 1, @workflow_execution.log_data.version
      assert_equal 1, @workflow_execution.log_data.size

      assert_equal test_name, @workflow_execution.name
      expected_tags = { createdBy: @user.email, namespaceId: @workflow_execution.namespace.puid,
                        samplesCount: @workflow_execution.samples_workflow_executions.size.to_s }
      assert_equal expected_tags, @workflow_execution.tags.transform_keys(&:to_sym)
      assert_enqueued_jobs(1, except: Turbo::Streams::BroadcastStreamJob)
    end

    test "create workflow execution with incorrect permissions" do
      user = users(:jane_doe)

      workflow_params = {
        namespace_id: @project.namespace.id,
        metadata:
          { pipeline_id: "phac-nml/iridanextexample",
            workflow_version: "1.0.2" },
        submitter_id: user.id,
        samples_workflow_executions_attributes: @samples_workflow_executions_attributes
      }

      exception = assert_raises(ActionPolicy::Unauthorized) do
        WorkflowExecutions::CreateService.new(user, workflow_params).execute
      end

      assert_equal Namespaces::ProjectNamespacePolicy, exception.policy
      assert_equal :submit_workflow?, exception.rule
      assert exception.result.reasons.is_a?(::ActionPolicy::Policy::FailureReasons)
      assert_equal I18n.t(:'action_policy.policy.namespaces/project_namespace.submit_workflow?', name: @project.name),
                   exception.result.message
    end

    test "create new workflow execution with non matching sample puid in sample sheet" do
      samples_workflow_executions_attributes = {
        '0': {
          sample_id: @sample.id,
          samplesheet_params: {
            sample: samples(:sample2).puid,
            fastq_1: @attachment.to_global_id # belongs to :sample1 # rubocop:disable Naming/VariableNumber
          }
        }
      }

      workflow_params = {
        name: "Autoset Sample Test",
        metadata:
          { pipeline_id: "phac-nml/iridanextexample",
            workflow_version: "1.0.2" },
        submitter_id: @user.id,
        namespace_id: @project.namespace.id,
        samples_workflow_executions_attributes: samples_workflow_executions_attributes
      }

      @workflow_execution = WorkflowExecutions::CreateService.new(@user, workflow_params).execute

      assert @workflow_execution.persisted?
      assert_equal 1, @workflow_execution.reload.samples_workflow_executions.size
      assert_equal samples(:sample1).puid,
                   @workflow_execution.samples_workflow_executions.first.samplesheet_params["sample"]
      assert_enqueued_jobs(1, except: Turbo::Streams::BroadcastStreamJob)
    end

    test "create new workflow execution with non matching attachments to sample" do
      samples_workflow_executions_attributes = {
        '0': {
          sample_id: samples(:sample2).id,
          samplesheet_params: {
            sample: samples(:sample2).puid,
            fastq_1: attachments(:attachment1).to_global_id # belongs to :sample1 # rubocop:disable Naming/VariableNumber
          }
        }
      }

      workflow_params = {
        name: "Non Matching Attachment Test",
        metadata:
          { pipeline_id: "phac-nml/iridanextexample",
            workflow_version: "1.0.2" },
        submitter_id: @user.id,
        namespace_id: @project.namespace.id,
        samples_workflow_executions_attributes: samples_workflow_executions_attributes
      }

      @workflow_execution = WorkflowExecutions::CreateService.new(@user, workflow_params).execute

      assert_includes @workflow_execution.errors.full_messages,
                      I18n.t(
                        "validators.workflow_execution_samplesheet_params_validator.sample_attachment_error",
                        property: "fastq_1",
                        sample_id: samples(:sample2).puid
                      )
      assert_enqueued_jobs(0, except: Turbo::Streams::BroadcastStreamJob)
    end

    test "create new workflow execution with array sample attributes" do
      samples_workflow_executions_attributes = [
        {
          sample_id: @sample.id,
          samplesheet_params: {
            sample: @sample.puid,
            fastq_1: @attachment.to_global_id # rubocop:disable Naming/VariableNumber
          }
        }
      ]

      workflow_params = {
        name: "Array Attribute Samples Test",
        metadata:
          { pipeline_id: "phac-nml/iridanextexample",
            workflow_version: "1.0.2" },
        submitter_id: @user.id,
        namespace_id: @project.namespace.id,
        samples_workflow_executions_attributes: samples_workflow_executions_attributes
      }

      @workflow_execution = WorkflowExecutions::CreateService.new(@user, workflow_params).execute

      assert @workflow_execution.persisted?
      assert_equal 1, @workflow_execution.samples_workflow_executions.size
      assert_equal "1", @workflow_execution.tags["samplesCount"]
      assert_enqueued_jobs(1, except: Turbo::Streams::BroadcastStreamJob)
    end

    test "create new workflow execution with invalid attachment gid format" do
      samples_workflow_executions_attributes = {
        '0': {
          sample_id: @sample.id,
          samplesheet_params: {
            sample: @sample.puid,
            fastq_1: "not-a-gid" # rubocop:disable Naming/VariableNumber
          }
        }
      }

      workflow_params = {
        name: "Invalid GID Format Test",
        metadata:
          { pipeline_id: "phac-nml/iridanextexample",
            workflow_version: "1.0.2" },
        submitter_id: @user.id,
        namespace_id: @project.namespace.id,
        samples_workflow_executions_attributes: samples_workflow_executions_attributes
      }

      @workflow_execution = WorkflowExecutions::CreateService.new(@user, workflow_params).execute

      assert_includes @workflow_execution.errors.full_messages,
                      I18n.t(
                        "validators.workflow_execution_samplesheet_params_validator.attachment_gid_error",
                        property: "fastq_1",
                        sample_id: @sample.puid
                      )
      assert_enqueued_jobs(0, except: Turbo::Streams::BroadcastStreamJob)
    end

    test "create new workflow execution with missing attachment record gid" do
      missing_attachment_gid = @attachment.to_global_id.to_s.sub(%r{/[^/]+\z}, "/does-not-exist")

      samples_workflow_executions_attributes = {
        '0': {
          sample_id: @sample.id,
          samplesheet_params: {
            sample: @sample.puid,
            fastq_1: missing_attachment_gid # rubocop:disable Naming/VariableNumber
          }
        }
      }

      workflow_params = {
        name: "Missing Attachment Record Test",
        metadata:
          { pipeline_id: "phac-nml/iridanextexample",
            workflow_version: "1.0.2" },
        submitter_id: @user.id,
        namespace_id: @project.namespace.id,
        samples_workflow_executions_attributes: samples_workflow_executions_attributes
      }

      @workflow_execution = WorkflowExecutions::CreateService.new(@user, workflow_params).execute

      assert_includes @workflow_execution.errors.full_messages,
                      I18n.t(
                        "validators.workflow_execution_samplesheet_params_validator.sample_attachment_error",
                        property: "fastq_1",
                        sample_id: @sample.puid
                      )
      assert_enqueued_jobs(0, except: Turbo::Streams::BroadcastStreamJob)
    end

    test "create new workflow execution with blank required file cell" do
      samples_workflow_executions_attributes = {
        '0': {
          sample_id: @sample.id,
          samplesheet_params: {
            sample: @sample.puid,
            fastq_1: nil # rubocop:disable Naming/VariableNumber
          }
        }
      }

      workflow_params = {
        name: "Blank Required File Cell Test",
        metadata:
          { pipeline_id: "phac-nml/iridanextexample",
            workflow_version: "1.0.2" },
        submitter_id: @user.id,
        namespace_id: @project.namespace.id,
        samples_workflow_executions_attributes: samples_workflow_executions_attributes
      }

      @workflow_execution = WorkflowExecutions::CreateService.new(@user, workflow_params).execute

      assert_includes @workflow_execution.errors.full_messages,
                      I18n.t(
                        "validators.workflow_execution_samplesheet_params_validator.blank_error",
                        property: "fastq_1",
                        sample_id: @sample.puid
                      )
      assert_enqueued_jobs(0, except: Turbo::Streams::BroadcastStreamJob)
    end

    test "does not create samples workflow executions when transaction rolls back after save!" do
      workflow_params = {
        metadata:
          { pipeline_id: "phac-nml/iridanextexample",
            workflow_version: "1.0.2" },
        submitter_id: @user.id,
        namespace_id: @project.namespace.id,
        samples_workflow_executions_attributes: @samples_workflow_executions_attributes
      }

      assert_no_difference(-> { SamplesWorkflowExecution.count }, -> { WorkflowExecution.count }) do
        WorkflowExecutions::CreateService.new(@user, workflow_params).execute
      end
    end

    test "validate_required_workflow_params adds error when required path param is blank" do
      service = WorkflowExecutions::CreateService.new(@user, {
                                                        metadata: {
                                                          pipeline_id: "phac-nml/iridanextexample",
                                                          workflow_version: "1.0.2"
                                                        },
                                                        namespace_id: @project.namespace.id,
                                                        submitter_id: @user.id,
                                                        samples_workflow_executions_attributes: @samples_workflow_executions_attributes # rubocop:disable Layout/LineLength
                                                      })

      fake_workflow = Struct.new(:workflow_params).new(
        {
          input_output_options: {
            properties: {
              reference: {
                required: true,
                format: "path"
              }
            }
          }
        }
      )

      workflow_execution = WorkflowExecution.new(workflow_params: { "reference" => "" })

      service.workflow = fake_workflow
      service.instance_variable_set(:@workflow_execution, workflow_execution)

      service.validate_required_workflow_params

      assert_includes workflow_execution.errors[:base],
                      I18n.t("workflow_executions.create.required_workflow_param_blank", property: :reference)
    end

    test "validate_required_workflow_params does not add error when required path param is present" do
      service = WorkflowExecutions::CreateService.new(@user, {
                                                        metadata: {
                                                          pipeline_id: "phac-nml/iridanextexample",
                                                          workflow_version: "1.0.2"
                                                        },
                                                        namespace_id: @project.namespace.id,
                                                        submitter_id: @user.id,
                                                        samples_workflow_executions_attributes: @samples_workflow_executions_attributes # rubocop:disable Layout/LineLength
                                                      })

      fake_workflow = Struct.new(:workflow_params).new(
        {
          input_output_options: {
            properties: {
              reference: {
                required: true,
                format: "file-path"
              }
            }
          }
        }
      )

      workflow_execution = WorkflowExecution.new(workflow_params: { "reference" => "gid://app/Attachment/1" })

      service.workflow = fake_workflow
      service.instance_variable_set(:@workflow_execution, workflow_execution)

      service.validate_required_workflow_params

      assert_empty workflow_execution.errors[:base]
    end

    test "validate_required_workflow_params rejects blank required text params" do
      service = WorkflowExecutions::CreateService.new(@user, {
                                                        metadata: {
                                                          pipeline_id: "phac-nml/iridanextexample",
                                                          workflow_version: "1.0.2"
                                                        },
                                                        namespace_id: @project.namespace.id,
                                                        submitter_id: @user.id,
                                                        samples_workflow_executions_attributes: @samples_workflow_executions_attributes # rubocop:disable Layout/LineLength
                                                      })

      fake_workflow = Struct.new(:workflow_params).new(
        {
          input_output_options: {
            properties: {
              project_name: {
                required: true,
                format: nil
              }
            }
          }
        }
      )

      workflow_execution = WorkflowExecution.new(workflow_params: { "project_name" => "" })

      service.workflow = fake_workflow
      service.instance_variable_set(:@workflow_execution, workflow_execution)

      service.validate_required_workflow_params

      assert_includes workflow_execution.errors[:base],
                      I18n.t("workflow_executions.create.required_workflow_param_blank", property: :project_name)
    end

    test "validate_required_workflow_params ignores the generated samplesheet input param" do
      service = WorkflowExecutions::CreateService.new(@user, {
                                                        metadata: {
                                                          pipeline_id: "phac-nml/iridanextexample",
                                                          workflow_version: "1.0.2"
                                                        },
                                                        namespace_id: @project.namespace.id,
                                                        submitter_id: @user.id,
                                                        samples_workflow_executions_attributes: @samples_workflow_executions_attributes # rubocop:disable Layout/LineLength
                                                      })

      fake_workflow = Struct.new(:workflow_params).new(
        {
          input_output_options: {
            properties: {
              input: {
                required: true,
                format: "file-path"
              }
            }
          }
        }
      )

      workflow_execution = WorkflowExecution.new(workflow_params: {})

      service.workflow = fake_workflow
      service.instance_variable_set(:@workflow_execution, workflow_execution)

      service.validate_required_workflow_params

      assert_empty workflow_execution.errors[:base]
    end

    %w[string integer number boolean].each do |type|
      [ nil, "", "   " ].each_with_index do |value, index|
        test "required #{type} workflow param rejects blank value #{index} before persistence" do
          params = {
            metadata: { pipeline_id: "phac-nml/iridanextexample", workflow_version: "1.0.2" },
            namespace_id: @project.namespace.id,
            name: "Required parameter validation",
            workflow_params: { required_param: value },
            samples_workflow_executions_attributes: @samples_workflow_executions_attributes
          }
          service = WorkflowExecutions::CreateService.new(@user, params)
          definitions = service.workflow.workflow_params
          definitions[:input_output_options][:properties][:required_param] = { type:, required: true }
          service.workflow.stubs(:workflow_params).returns(definitions)

          assert_no_difference [ "WorkflowExecution.count", "SamplesWorkflowExecution.count" ] do
            assert_no_enqueued_jobs only: WorkflowExecutionPreparationJob do
              execution = service.execute
              assert_includes execution.errors[:base],
                              I18n.t("workflow_executions.create.required_workflow_param_blank",
                                     property: :required_param)
            end
          end
        end
      end
    end

    test "required numeric zero and boolean false are valid values" do
      service = WorkflowExecutions::CreateService.allocate
      service.workflow = Struct.new(:workflow_params).new({
                                                            options: { properties: {
                                                              count: { type: "integer", required: true },
                                                              enabled: { type: "boolean", required: true },
                                                              optional: { type: "string", required: false }
                                                            } }
                                                          })
      execution = WorkflowExecution.new(workflow_params: { count: 0, enabled: false })
      service.instance_variable_set(:@workflow_execution, execution)

      service.validate_required_workflow_params

      assert_empty execution.errors[:base]
    end

    test "omitted required params fall back to their schema default" do
      service = WorkflowExecutions::CreateService.allocate
      service.workflow = Struct.new(:workflow_params).new({
                                                            options: { properties: {
                                                              platform: { type: "string", required: true,
                                                                          default: "illumina" },
                                                              blank_default: { type: "string", required: true,
                                                                               default: "" }
                                                            } }
                                                          })
      execution = WorkflowExecution.new(workflow_params: {})
      service.instance_variable_set(:@workflow_execution, execution)

      service.validate_required_workflow_params

      assert_equal [ I18n.t("workflow_executions.create.required_workflow_param_blank", property: :blank_default) ],
                   execution.errors[:base]
    end
  end
end

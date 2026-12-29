# frozen_string_literal: true

require "test_helper"

class TrackActivityTest < ActiveSupport::TestCase
  setup do
    @project_namespace = namespaces_project_namespaces(:project1_namespace)
    @project2_namespace = namespaces_project_namespaces(:project2_namespace)
    @group = groups(:group_one)
    @group_two = groups(:group_two)
    @user = users(:john_doe)
  end

  def build_activity(trackable, key:, params: {}, owner: :unset)
    options = { key: key, parameters: params }
    options[:owner] = owner unless owner == :unset
    trackable.create_activity(**options)
  end

  # ---------------------------------------------------------------------
  # human_readable_activity / top level routing + filtering
  # ---------------------------------------------------------------------

  test "human_readable_activity skips activities whose member_email contains automation" do
    activity = build_activity(@project_namespace, key: "namespaces_project_namespace.member.create",
                                                  params: { member_email: "project-123-automation-bot@localhost",
                                                            action: "member_create" })

    assert_empty @project_namespace.human_readable_activity([ activity ])
  end

  test "human_readable_activity ignores non-Namespace trackable types and unmatched keys" do
    other_trackable_activity = PublicActivity::Activity.create!(
      trackable_type: "Project",
      trackable_id: projects(:project1).id,
      key: "project.create",
      parameters: {},
      created_at: Time.zone.now,
      updated_at: Time.zone.now
    )

    unmatched_key_activity = build_activity(@project_namespace, key: "unrelated.unmatched_key")

    result = @project_namespace.human_readable_activity([ other_trackable_activity, unmatched_key_activity ])

    assert_empty result
  end

  test "human_readable_activity routes Namespace activities to project, group or workflow_execution handlers" do
    project_activity = build_activity(@project_namespace, key: "namespaces_project_namespace.create")
    group_activity = build_activity(@group, key: "group.create")
    workflow_activity = build_activity(@project_namespace, key: "workflow_execution.automated_workflow.launch",
                                                            params: {
                                                              workflow_id: workflow_executions(:workflow_execution_valid).id,
                                                              sample_id: samples(:sample1).id,
                                                              sample_puid: samples(:sample1).puid
                                                            })

    result = @project_namespace.human_readable_activity([ project_activity, group_activity, workflow_activity ])

    assert_equal 3, result.length
    assert_equal "Namespace", result[0][:type]
    assert_equal @project_namespace, result[0][:current_project]
    assert_equal "Namespace", result[1][:type]
    assert_equal @group, result[1][:group]
    assert_equal "WorkflowExecution", result[2][:type]
    assert_equal workflow_executions(:workflow_execution_valid), result[2][:workflow_execution]
    assert_equal samples(:sample1), result[2][:sample]
  end

  # ---------------------------------------------------------------------
  # project_activity
  # ---------------------------------------------------------------------

  test "project_activity returns base params only when there is no action parameter" do
    activity = public_activity_activities(:project1_namespace_create)

    result = @project_namespace.human_readable_activity([ activity ]).first

    assert_equal activity.id, result[:id]
    assert_equal "activity.namespaces_project_namespace.create_html", result[:key]
    assert_equal I18n.t("activerecord.concerns.track_activity.system"), result[:user]
    assert_equal @project_namespace, result[:current_project]
    assert_equal @project_namespace.name, result[:name]
    assert_equal "Namespace", result[:type]
    assert_equal "default", result[:action]
    assert_nil result[:member]
  end

  test "project_activity reports the action key when present" do
    activity = public_activity_activities(:project1_namespace_member_james_doe_create)

    result = @project_namespace.human_readable_activity([ activity ]).first

    assert_equal "member_create", result[:action]
  end

  test "project_activity resolves member_create/member_update/member_destroy via with_deleted lookups" do
    create_activity = public_activity_activities(:project1_namespace_member_james_doe_create)
    create_result = @project_namespace.human_readable_activity([ create_activity ]).first
    assert_equal members(:project_one_member_james_doe), create_result[:member]
    assert_equal "james.doe@localhost", create_result[:member_email]

    update_activity = build_activity(@project_namespace, key: "namespaces_project_namespace.member.update",
                                                         params: { member_email: "ryan.doe@localhost",
                                                                   action: "member_update" })
    update_result = @project_namespace.human_readable_activity([ update_activity ]).first
    assert_equal members(:project_one_member_ryan_doe), update_result[:member]

    members(:project_one_member_ryan_doe).destroy
    destroy_activity = build_activity(@project_namespace, key: "namespaces_project_namespace.member.destroy",
                                                          params: { member_email: "ryan.doe@localhost",
                                                                    action: "member_destroy" })
    destroy_result = @project_namespace.human_readable_activity([ destroy_activity ]).first
    assert_equal members(:project_one_member_ryan_doe), destroy_result[:member]

    no_match_activity = build_activity(@project_namespace, key: "namespaces_project_namespace.member.create",
                                                           params: { member_email: "ghost@localhost",
                                                                     action: "member_create" })
    no_match_result = @project_namespace.human_readable_activity([ no_match_activity ]).first
    assert_nil no_match_result[:member]
  end

  test "project_activity and group_activity resolve group_link_params for create/update/destroy" do
    found_link = namespace_group_links(:namespace_group_link18)

    %w[group_link_create group_link_update group_link_destroy].each do |action|
      activity = build_activity(@project_namespace, key: "namespaces_project_namespace.namespace_group_link.#{action}",
                                                    params: { group_puid: groups(:group_charlie).puid,
                                                              namespace_puid: @project_namespace.puid,
                                                              action: action })
      result = @project_namespace.human_readable_activity([ activity ]).first
      assert_equal found_link, result[:group_link]
    end

    %w[group_link_created group_link_updated group_link_destroyed].each do |action|
      activity = build_activity(groups(:group_charlie), key: "group.namespace_group_link.#{action}",
                                                        params: { group_puid: groups(:group_charlie).puid,
                                                                  namespace_puid: @project_namespace.puid,
                                                                  action: action })
      result = groups(:group_charlie).human_readable_activity([ activity ]).first
      assert_equal found_link, result[:group_link]
    end

    missing_link_activity = build_activity(@project_namespace,
                                           key: "namespaces_project_namespace.namespace_group_link.create",
                                           params: { group_puid: "INXT_GRP_NONEXISTENT",
                                                     namespace_puid: "INXT_PRJ_NONEXISTENT",
                                                     action: "group_link_create" })
    missing_link_result = @project_namespace.human_readable_activity([ missing_link_activity ]).first
    assert_nil missing_link_result[:group_link]
  end

  test "transfer_activity_parameters covers project/group transfers and sample transfer/clone variants" do
    project_transfer = build_activity(@project_namespace, key: "namespaces_project_namespace.transfer",
                                                          params: { old_namespace: "Group 1", new_namespace: "Group 2",
                                                                    project_id: projects(:project1).id,
                                                                    project_puid: projects(:project1).puid,
                                                                    action: "project_namespace_transfer" })
    project_transfer_result = @project_namespace.human_readable_activity([ project_transfer ]).first
    assert_equal "Group 1", project_transfer_result[:old_namespace]
    assert_equal "Group 2", project_transfer_result[:new_namespace]
    assert_equal namespaces_project_namespaces(:project1_namespace), project_transfer_result[:project]

    group_namespace_transfer = build_activity(@group_two, key: "group.transfer_in",
                                                          params: { transferred_group_id: groups(:subgroup1).id,
                                                                    transferred_group_puid: groups(:subgroup1).puid,
                                                                    old_namespace: groups(:group_one).puid,
                                                                    new_namespace: @group_two.puid,
                                                                    action: "group_namespace_transfer" })
    group_transfer_result = @group_two.human_readable_activity([ group_namespace_transfer ]).first
    assert_equal groups(:subgroup1), group_transfer_result[:transferred_group]
    assert_equal groups(:subgroup1).puid, group_transfer_result[:transferred_group_puid]

    sample_transfer = public_activity_activities(:project1_namespace_sample_transfer)
    sample_transfer_result = @project_namespace.human_readable_activity([ sample_transfer ]).first
    assert_equal namespaces_project_namespaces(:project2_namespace), sample_transfer_result[:target_project]
    assert_equal 1, sample_transfer_result[:transferred_samples_count]

    group_sample_transfer = public_activity_activities(:group_sample_transfer_sample_transfer)
    group_sample_transfer_result = groups(:group_sample_transfer)
                                   .human_readable_activity([ group_sample_transfer ]).first
    assert_equal 3, group_sample_transfer_result[:transferred_samples_count]

    sample_clone = public_activity_activities(:project1_namespace_sample_clone)
    sample_clone_result = @project_namespace.human_readable_activity([ sample_clone ]).first
    assert_equal namespaces_project_namespaces(:project2_namespace), sample_clone_result[:target_project]
    assert_equal 1, sample_clone_result[:cloned_samples_count]

    group_sample_clone = build_activity(@group, key: "group.samples.clone",
                                               params: { cloned_samples_count: 2, action: "group_sample_clone" })
    group_sample_clone_result = @group.human_readable_activity([ group_sample_clone ]).first
    assert_equal 2, group_sample_clone_result[:cloned_samples_count]
  end

  test "workflow_execution_activity_params merges workflow_executions_deleted_count for workflow_execution_destroy" do
    activity = public_activity_activities(:project1_namespace_workflow_execution_destroy)

    result = @project_namespace.human_readable_activity([ activity ]).first

    assert_equal 3, result[:workflow_executions_deleted_count]
  end

  test "automated_pipeline_activity_params merges automated_pipeline_id for create/destroy" do
    create_activity = public_activity_activities(:project1_namespace_automated_workflow_execution_create)
    create_result = @project_namespace.human_readable_activity([ create_activity ]).first
    assert_equal automated_workflow_executions(:valid_automated_workflow_execution).id,
                 create_result[:automated_pipeline_id]

    destroy_activity = build_activity(@project_namespace, key: "namespaces_project_namespace.automated_pipeline.destroy",
                                                          params: {
                                                            automated_pipeline_id:
                                                              automated_workflow_executions(:valid_automated_workflow_execution).id,
                                                            action: "automated_pipeline_destroy"
                                                          })
    destroy_result = @project_namespace.human_readable_activity([ destroy_activity ]).first
    assert_equal automated_workflow_executions(:valid_automated_workflow_execution).id,
                 destroy_result[:automated_pipeline_id]
  end

  test "sample activity params cover create/update/destroy and attachment create/destroy and metadata_update" do
    %w[sample_create sample_update sample_destroy attachment_create attachment_destroy metadata_update].each do |action|
      activity = build_activity(@project_namespace, key: "namespaces_project_namespace.samples.#{action}",
                                                    params: { sample_id: samples(:sample1).id,
                                                              sample_puid: samples(:sample1).puid,
                                                              action: action })
      result = @project_namespace.human_readable_activity([ activity ]).first
      assert_equal samples(:sample1), result[:sample], "expected sample resolved for action #{action}"
      assert_equal samples(:sample1).puid, result[:sample_puid]
    end
  end

  test "metadata_template params cover create/update/destroy for project and group namespaces" do
    %w[metadata_template_create metadata_template_update metadata_template_destroy].each do |action|
      project_activity = build_activity(@project_namespace, key: "namespaces_project_namespace.metadata_template.#{action}",
                                                            params: {
                                                              template_id: metadata_templates(:valid_metadata_template).id,
                                                              template_name: "Valid Template",
                                                              action: action
                                                            })
      project_result = @project_namespace.human_readable_activity([ project_activity ]).first
      assert_equal metadata_templates(:valid_metadata_template), project_result[:template]
      assert_equal "Valid Template", project_result[:template_name]

      group_activity = build_activity(@group, key: "group.metadata_template.#{action}",
                                              params: {
                                                template_id: metadata_templates(:valid_group_metadata_template).id,
                                                template_name: "Valid Group Template",
                                                action: action
                                              })
      group_result = @group.human_readable_activity([ group_activity ]).first
      assert_equal metadata_templates(:valid_group_metadata_template), group_result[:template]
      assert_equal "Valid Group Template", group_result[:template_name]
    end
  end

  test "samples import params cover project and group import_samples actions" do
    project_activity = public_activity_activities(:project1_namespace_sample_import_create)
    project_result = @project_namespace.human_readable_activity([ project_activity ]).first
    assert_equal 1, project_result[:imported_samples_count]

    group_activity = public_activity_activities(:group1_sample_import_create)
    group_result = @group.human_readable_activity([ group_activity ]).first
    assert_equal 2, group_result[:imported_samples_count]
  end

  test "bulk sample params cover sample_destroy_multiple, group_samples_destroy and bulk metadata update actions" do
    sample_destroy_multiple = build_activity(@project_namespace, key: "namespaces_project_namespace.samples.destroy_multiple",
                                                                params: { samples_deleted_count: 4,
                                                                          reason: "duplicate",
                                                                          action: "sample_destroy_multiple" })
    sample_destroy_multiple_result = @project_namespace.human_readable_activity([ sample_destroy_multiple ]).first
    assert_equal 4, sample_destroy_multiple_result[:samples_deleted_count]
    assert_equal "duplicate", sample_destroy_multiple_result[:reason]

    group_samples_destroy = public_activity_activities(:group1_sample_destroy)
    group_samples_destroy_result = @group.human_readable_activity([ group_samples_destroy ]).first
    assert_equal 2, group_samples_destroy_result[:samples_deleted_count]

    project_bulk_metadata_update = build_activity(@project_namespace,
                                                  key: "namespaces_project_namespace.samples.bulk_metadata_update",
                                                  params: { imported_metadata_samples_count: 5,
                                                            action: "project_bulk_metadata_update" })
    project_bulk_result = @project_namespace.human_readable_activity([ project_bulk_metadata_update ]).first
    assert_equal 5, project_bulk_result[:imported_metadata_samples_count]

    group_bulk_metadata_update = build_activity(@group, key: "group.samples.bulk_metadata_update",
                                                       params: { imported_metadata_samples_count: 6,
                                                                 action: "group_bulk_metadata_update" })
    group_bulk_result = @group.human_readable_activity([ group_bulk_metadata_update ]).first
    assert_equal 6, group_bulk_result[:imported_metadata_samples_count]
  end

  test "additional_group_activity_params covers group_subgroup_create and group_subgroup_destroy" do
    create_activity = public_activity_activities(:group1_subgroup_create)
    create_result = @group.human_readable_activity([ create_activity ]).first
    assert_equal groups(:subgroup1), create_result[:created_group]
    assert_equal groups(:subgroup1).puid, create_result[:created_group_puid]

    destroy_activity = build_activity(@group, key: "group.subgroups.destroy",
                                              params: { removed_group_puid: groups(:subgroup1).puid,
                                                        action: "group_subgroup_destroy" })
    destroy_result = @group.human_readable_activity([ destroy_activity ]).first
    assert_equal groups(:subgroup1).puid, destroy_result[:removed_group_puid]
  end

  test "group_activity resolves the project and project_puid base params when project_id is present" do
    activity = public_activity_activities(:group1_project_create)

    result = @group.human_readable_activity([ activity ]).first

    assert_equal namespaces_project_namespaces(:project1_namespace), result[:project]
    assert_equal "INXT_PRJ_AAAAAAAAAA", result[:project_puid]
  end

  test "group_activity leaves project nil when project_id is absent or unresolved" do
    activity_without_project_id = public_activity_activities(:group1_subgroup_create)
    result_without_project_id = @group.human_readable_activity([ activity_without_project_id ]).first
    assert_nil result_without_project_id[:project]

    activity_with_unknown_project_id = build_activity(@group, key: "group.projects.create",
                                                              params: { project_id: SecureRandom.uuid })
    unknown_project_result = @group.human_readable_activity([ activity_with_unknown_project_id ]).first
    assert_nil unknown_project_result[:project]
  end

  # ---------------------------------------------------------------------
  # activity_creator
  # ---------------------------------------------------------------------

  test "activity_creator returns the owner email when an owner is present" do
    activity = build_activity(@project_namespace, key: "namespaces_project_namespace.create", owner: @user)

    result = @project_namespace.human_readable_activity([ activity ]).first

    assert_equal @user.email, result[:user]
  end

  test "activity_creator falls back to system when there is no owner and no owner_id" do
    activity = build_activity(@project_namespace, key: "namespaces_project_namespace.create")

    result = @project_namespace.human_readable_activity([ activity ]).first

    assert_equal I18n.t("activerecord.concerns.track_activity.system"), result[:user]
  end

  test "activity_creator resolves owner_id via with_deleted when the owner association is scoped out" do
    user = users(:ryan_doe)
    activity = PublicActivity::Activity.create!(trackable: @project_namespace, trackable_type: "Namespace",
                                                key: "namespaces_project_namespace.create", parameters: {},
                                                owner_type: "User", owner_id: user.id)
    user.destroy

    assert_nil activity.reload.owner

    result = @project_namespace.human_readable_activity([ activity ]).first

    assert_equal user.email, result[:user]
  end

  test "activity_creator falls back to system when owner_id does not resolve to any user" do
    activity = PublicActivity::Activity.create!(trackable: @project_namespace, trackable_type: "Namespace",
                                                key: "namespaces_project_namespace.create", parameters: {},
                                                owner_type: "User", owner_id: SecureRandom.uuid)

    result = @project_namespace.human_readable_activity([ activity ]).first

    assert_equal I18n.t("activerecord.concerns.track_activity.system"), result[:user]
  end

  # ---------------------------------------------------------------------
  # activity_trackable
  # ---------------------------------------------------------------------

  test "activity_trackable falls back to get_object_by_id when trackable has been soft deleted" do
    deleted_namespace = namespaces_project_namespaces(:project2_namespace)
    deleted_namespace.update_column(:deleted_at, Time.current)

    activity = PublicActivity::Activity.new(trackable_type: "Namespace", trackable_id: deleted_namespace.id,
                                            key: "namespaces_project_namespace.create", parameters: {})
    activity.save!(validate: false)

    assert_nil activity.trackable

    result = @project_namespace.human_readable_activity([ activity ]).first

    assert_equal deleted_namespace, result[:current_project]
    assert_equal deleted_namespace.name, result[:name]
  end

  # ---------------------------------------------------------------------
  # get_object_by_id
  # ---------------------------------------------------------------------

  test "get_object_by_id returns nil for the Project relation branch when no project is found" do
    result = @group.send(:get_object_by_id, SecureRandom.uuid, Project)

    assert_nil result
  end
end

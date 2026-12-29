# frozen_string_literal: true

require "test_helper"

class ProjectNamespaceTest < ActiveSupport::TestCase
  def setup
    @project_namespace = namespaces_project_namespaces(:project1_namespace)
    @group_one = groups(:group_one)
  end

  test "valid user namespace" do
    assert @project_namespace.valid?
  end

  test "invalid with namespace public if parent is private" do
    @project_namespace.public = true
    @project_namespace.save

    assert_not_nil @project_namespace.errors[:public]
  end

  test "#ancestors" do
    assert_equal [], @project_namespace.ancestors
  end

  test "#ancestor_ids" do
    assert_equal [], @project_namespace.ancestor_ids
  end

  test "#self_and_ancestors" do
    assert_equal [ @project_namespace ], @project_namespace.self_and_ancestors
  end

  test "#descendants" do
    assert_equal [],  @project_namespace.descendants
  end

  test "#self_and_descendants" do
    assert_equal [ @project_namespace ], @project_namespace.self_and_descendants
  end

  test "#human_name" do
    assert_equal @project_namespace.route.name, @project_namespace.human_name
  end

  test "#group_namespace?" do
    assert_not @project_namespace.group_namespace?
  end

  test "#project_namespace?" do
    assert @project_namespace.project_namespace?
  end

  test "#user_namespace?" do
    assert_not @project_namespace.user_namespace?
  end

  test "#owner_required?" do
    assert @project_namespace.owner_required?
  end

  test "#validate_type" do
    assert_nil @project_namespace.validate_type
  end

  test "#validate_parent_type" do
    assert_nil @project_namespace.validate_parent_type
  end

  test "#full_name" do
    assert_equal @project_namespace.route.name, @project_namespace.full_name
  end

  test "#full_path" do
    assert_equal @project_namespace.route.path, @project_namespace.full_path
  end

  test "#abbreviated_path" do
    assert_equal "g/project-1", @project_namespace.abbreviated_path
  end

  test "#destroy removes dependant project, and members" do
    members_count = @project_namespace.project_members.count
    assert_difference(
      -> { Namespaces::ProjectNamespace.count } => -1,
      -> { Project.count } => -1,
      -> { Member.count } => (members_count * -1)
    ) do
      @project_namespace.destroy
    end
  end

  test "#destroy removes dependant project, and members, then they are restored" do
    members_count = @project_namespace.project_members.count
    assert_difference(
      -> { Namespaces::ProjectNamespace.count } => -1,
      -> { Project.count } => -1,
      -> { Member.count } => (members_count * -1)
    ) do
      @project_namespace.destroy
    end

    assert_difference(
      -> { Namespaces::ProjectNamespace.count } => +1,
      -> { Project.count } => +1,
      -> { Member.count } => members_count
    ) do
      Namespaces::ProjectNamespace.restore(@project_namespace.id, recursive: true)
    end
  end

  test "share project namespace with group and get ancestors namespace_group_links" do
    project_namespace = namespaces_project_namespaces(:project25_namespace)

    namespace_group_link1 = namespace_group_links(:namespace_group_link2)

    namespace_group_link2 = namespace_group_links(:namespace_group_link3)

    namespace_group_links = project_namespace.shared_with_group_links.of_ancestors

    assert namespace_group_links.include?(namespace_group_link1)
    assert_not namespace_group_links.include?(namespace_group_link2)
  end

  test "share project namespace with group and get ancestor and self namespace_group_links" do
    project_namespace = namespaces_project_namespaces(:project25_namespace)

    namespace_group_link1 = namespace_group_links(:namespace_group_link2)

    namespace_group_link2 = namespace_group_links(:namespace_group_link3)

    namespace_group_links = project_namespace.shared_with_group_links.of_ancestors_and_self

    assert namespace_group_links.include?(namespace_group_link1)
    assert namespace_group_links.include?(namespace_group_link2)
  end

  test "project namespace should have metadata summary with metadata fields and their counts" do
    assert_equal 2, @project_namespace.metadata_summary.count
    assert @project_namespace.metadata_summary.key?("metadatafield1")
    assert @project_namespace.metadata_summary.key?("metadatafield2")
    assert_equal 10, @project_namespace.metadata_summary["metadatafield1"]
    assert_equal 35, @project_namespace.metadata_summary["metadatafield2"]
  end

  test "project has a puid" do
    assert @project_namespace.has_attribute?(:puid)
  end

  test "#model_prefix" do
    assert_equal "PRJ", Namespaces::ProjectNamespace.model_prefix
  end

  test "project namespace archivable/unarchivable" do
    assert @project_namespace.archivable?
    assert_not @project_namespace.archived?

    @project_namespace.archive!
    assert @project_namespace.archived?
    assert_not @project_namespace.archivable?
    assert_not Namespaces::ProjectNamespace.not_archived.exists?(@project_namespace.id)
    assert Namespaces::ProjectNamespace.archived.exists?(@project_namespace.id)

    @project_namespace.unarchive!
    assert @project_namespace.archivable?
    assert_not @project_namespace.archived?
    assert_not Namespaces::ProjectNamespace.archived.exists?(@project_namespace.id)
    assert Namespaces::ProjectNamespace.not_archived.exists?(@project_namespace.id)
  end

  test "project namespace with automation_bot" do
    bot = users(:project1_automation_bot)
    assert_equal bot, @project_namespace.automation_bot
  end

  test "project namespace without automation_bot" do
    namespace_without_bot = namespaces_project_namespaces(:project2_namespace)
    assert_nil namespace_without_bot.automation_bot
  end

  test "update metadata summary by update service with valid metadata" do
    deleted_metadata = { "metadatafield1" => 1 }
    added_metadata = { "metadatafield2" => 1 }
    assert_equal 10, @project_namespace["metadata_summary"]["metadatafield1"]
    assert_equal 35, @project_namespace["metadata_summary"]["metadatafield2"]
    assert_equal 633, @project_namespace.parent["metadata_summary"]["metadatafield1"]
    assert_equal 106, @project_namespace.parent["metadata_summary"]["metadatafield2"]

    @project_namespace.update_metadata_summary_by_update_service(deleted_metadata, added_metadata, true)

    assert_equal 9, @project_namespace.reload["metadata_summary"]["metadatafield1"]
    assert_equal 36, @project_namespace.reload["metadata_summary"]["metadatafield2"]

    assert_equal 632, @project_namespace.parent.reload["metadata_summary"]["metadatafield1"]
    assert_equal 107, @project_namespace.parent.reload["metadata_summary"]["metadatafield2"]
  end

  test "update metadata summary by bulk update service with valid metadata" do
    deleted_metadata = { "metadatafield1" => 5 }
    added_metadata = { "metadatafield2" => 100 }
    assert_equal 10, @project_namespace["metadata_summary"]["metadatafield1"]
    assert_equal 35, @project_namespace["metadata_summary"]["metadatafield2"]
    assert_equal 633, @project_namespace.parent["metadata_summary"]["metadatafield1"]
    assert_equal 106, @project_namespace.parent["metadata_summary"]["metadatafield2"]

    @project_namespace.update_metadata_summary_by_update_service(deleted_metadata, added_metadata, false)

    assert_equal 5, @project_namespace.reload["metadata_summary"]["metadatafield1"]
    assert_equal 135, @project_namespace.reload["metadata_summary"]["metadatafield2"]

    assert_equal 628, @project_namespace.parent.reload["metadata_summary"]["metadatafield1"]
    assert_equal 206, @project_namespace.parent.reload["metadata_summary"]["metadatafield2"]
  end

  test "update metadata summary by update service with empty metadata" do
    deleted_metadata = {}
    added_metadata = {}

    assert_no_changes -> { @project_namespace.reload.metadata_summary } do
      assert_no_changes -> { @project_namespace.parent.reload.metadata_summary } do
        @project_namespace.update_metadata_summary_by_update_service(deleted_metadata, added_metadata, true)
      end
    end
  end

  test "update metadata summary by sample deletion with valid metadata" do
    sample = samples(:sample30)

    assert_equal 10, @project_namespace["metadata_summary"]["metadatafield1"]
    assert_equal 35, @project_namespace["metadata_summary"]["metadatafield2"]
    assert_equal 633, @project_namespace.parent["metadata_summary"]["metadatafield1"]
    assert_equal 106, @project_namespace.parent["metadata_summary"]["metadatafield2"]

    @project_namespace.update_metadata_summary_by_sample_deletion(sample)

    assert_equal 9, @project_namespace.reload["metadata_summary"]["metadatafield1"]
    assert_equal 34, @project_namespace.reload["metadata_summary"]["metadatafield2"]
    assert_equal 632, @project_namespace.parent.reload["metadata_summary"]["metadatafield1"]
    assert_equal 105, @project_namespace.parent.reload["metadata_summary"]["metadatafield2"]
  end

  test "update metadata summary by sample deletion with empty metadata" do
    sample = samples(:sample30)
    sample.metadata = {}
    sample.metadata_provenance = {}
    sample.save

    assert_no_changes -> { @project_namespace.reload.metadata_summary } do
      assert_no_changes -> { @project_namespace.parent.reload.metadata_summary } do
        @project_namespace.update_metadata_summary_by_sample_deletion(sample)
      end
    end
  end

  test "update metadata summary by sample addition in a user namespace project" do
    project_namespace = namespaces_project_namespaces(:john_doe_project2_namespace)
    sample = samples(:sample32)

    assert_difference -> { project_namespace.reload.metadata_summary["metadatafield1"].to_i } => 1,
                      -> { project_namespace.reload.metadata_summary["metadatafield2"].to_i } => 1 do
      project_namespace.update_metadata_summary_by_sample_addition(sample)
    end
  end

  test "update metadata summary by sample addition with empty metadata" do
    sample = samples(:sample32)
    sample.metadata = {}

    assert_no_changes -> { @project_namespace.reload.metadata_summary } do
      @project_namespace.update_metadata_summary_by_sample_addition(sample)
    end
  end

  test "update metadata summary by sample transfer moves counts between namespaces" do
    old_namespaces = @project_namespace.self_and_ancestors_of_type([ Namespaces::ProjectNamespace.sti_name,
                                                                     Group.sti_name ])
    new_namespace = namespaces_project_namespaces(:john_doe_project2_namespace)
    new_namespaces = Namespace.where(id: new_namespace.id)

    assert_difference -> { @project_namespace.reload.metadata_summary["metadatafield1"] } => -3,
                      -> { @group_one.reload.metadata_summary["metadatafield1"] } => -3,
                      -> { new_namespace.reload.metadata_summary["metadatafield1"].to_i } => 3 do
      @project_namespace.update_metadata_summary_by_sample_transfer({ "metadatafield1" => 3 }, old_namespaces,
                                                                    new_namespaces)
    end
  end

  test "public project namespace is valid only in a public group" do
    @project_namespace.parent = groups(:public_group1)
    @project_namespace.public = true
    assert @project_namespace.validate_public_namespace_type

    @project_namespace.parent = @group_one
    @project_namespace.public = false
    assert @project_namespace.validate_public_namespace_type

    @project_namespace.public = true
    @project_namespace.validate_public_namespace_type
    assert_includes @project_namespace.errors.details[:public], { error: :invalid }
  end

  test "retrieve_project_activity returns activities trackable to the project namespace ordered by created_at desc" do
    project_namespace = namespaces_project_namespaces(:project1_namespace)
    older = public_activity_activities(:project1_namespace_create)
    older.update!(created_at: 2.days.ago)
    newer = public_activity_activities(:project1_namespace_sample_create)
    newer.update!(created_at: 1.hour.ago)

    activities = project_namespace.retrieve_project_activity

    assert activities.all? { |activity| activity.trackable_id == project_namespace.id }
    assert activities.all? { |activity| activity.trackable_type == "Namespace" }
    assert_includes activities, older
    assert_includes activities, newer
    assert_operator activities.index(newer), :<, activities.index(older)
  end
end

# frozen_string_literal: true

require "test_helper"

class ProjectTest < ActiveSupport::TestCase
  def setup
    @project = projects(:project1)
  end

  test "valid project" do
    assert @project.valid?
  end

  test "#to_param" do
    assert_equal @project.path, @project.to_param
  end

  test "#description" do
    assert_equal @project.namespace.description, @project.description
  end

  test "#name" do
    assert_equal @project.namespace.name, @project.name
  end

  test "#path" do
    assert_equal @project.namespace.path, @project.path
  end

  test "#human_name" do
    assert_equal @project.namespace.human_name, @project.human_name
  end

  test "#full_path" do
    assert_equal @project.namespace.full_path, @project.full_path
  end

  test "#destroy removes dependant project namespace" do
    assert_difference(-> { Namespaces::ProjectNamespace.count } => -1) do
      @project.destroy
    end
  end

  test "namespace restored from project.restore utilizing restore_namespace " do
    @project.destroy
    assert @project.deleted?

    @project.restore
    assert_not @project.reload.deleted?
  end

  test "namespace destroyed from project.destroy utilizing destroy_namespace" do
    project_namespace = namespaces_project_namespaces(:project1_namespace)

    assert_not project_namespace.deleted?
    @project.destroy

    assert project_namespace.reload.deleted?
  end

  test "samples_count for each project fixture should be correct" do
    # If you've added samples to fixtures, update the sample_count to the corresponding project/groups
    Project.find_each do |project|
      current_samples_count = project.samples.size
      Project.reset_counters(project.id, :samples)
      expected_samples_count = project.reload.samples.size
      assert_equal current_samples_count, expected_samples_count
    end
  end

  test "ransack filters by namespace aliases and sorts by name" do
    result = Project.ransack(name_eq: @project.name, puid_eq: @project.puid).result
    assert_equal [ @project ], result.to_a

    result = Project.ransack(namespace_name_cont: @project.name).result
    assert_includes result, @project

    sorted = Project.ransack(s: "name desc").result.map(&:name)
    assert_equal Project.joins(:namespace).order(Namespace.arel_table[:name].desc).map(&:name), sorted
  end

  test "transfer_samples_count_delta moves counts between projects and their group ancestors" do
    project31 = projects(:project31)
    group1 = groups(:group_one)
    group12 = groups(:group_twelve)

    assert_difference(-> { @project.reload.samples_count } => -2,
                      -> { project31.reload.samples_count } => 2,
                      -> { group1.reload.samples_count } => -2,
                      -> { group12.reload.samples_count } => 2) do
      Project.transfer_samples_count_delta(@project, project31, 2)
    end
  end

  test "transfer_samples_count_delta does nothing without transferred samples" do
    project31 = projects(:project31)

    [ nil, 0 ].each do |count|
      assert_no_difference [ -> { @project.reload.samples_count }, -> { project31.reload.samples_count } ] do
        Project.transfer_samples_count_delta(@project, project31, count)
      end
    end
  end

  test "saving a samples_count change propagates the delta to group ancestors" do
    assert_difference -> { groups(:group_one).reload.samples_count } => 3 do
      @project.update!(samples_count: @project.samples_count + 3)
    end
  end

  test "broadcast_refresh_later_to_samples_table refreshes the project and its ancestor groups" do
    groups = @project.namespace.self_and_ancestors_of_type(Group.sti_name).to_a
    assert_not_empty groups

    refreshed = []
    @project.stubs(:broadcast_refresh_later_to).with { |streamable, _| refreshed << streamable }
    @project.broadcast_refresh_later_to_samples_table
    assert_equal [ @project, *groups ], refreshed

    refreshed.clear
    @project.destroy
    @project.broadcast_refresh_later_to_samples_table
    assert_equal groups, refreshed, "a deleted project only refreshes its ancestor groups"
  end

  test "broadcast_refresh_later_to_samples_table skips soft deleted ancestor groups" do
    project = projects(:project31)
    project.namespace # load before its ancestors are soft deleted
    groups(:subgroup_twelve_a).destroy!

    refreshed = []
    project.stubs(:broadcast_refresh_later_to).with { |streamable, _| refreshed << streamable }
    project.broadcast_refresh_later_to_samples_table

    assert_equal [ project, groups(:group_twelve) ], refreshed
  end
end

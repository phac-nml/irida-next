# frozen_string_literal: true

require "test_helper"

class RoutableTest < ActiveSupport::TestCase
  test "Routable.find_by_full_path returns nil for a blank path" do
    assert_nil Routable.find_by_full_path(nil)
    assert_nil Routable.find_by_full_path("")
  end

  test "Routable.find_by_full_path returns nil when no route matches" do
    assert_nil Routable.find_by_full_path("no-such/path")
  end

  test "Routable.find_by_full_path returns the source of a matching route" do
    assert_equal groups(:subgroup1), Routable.find_by_full_path("group-1/subgroup-1")
  end

  test ".find_by_full_path returns the matching record of the model" do
    assert_equal groups(:subgroup1), Group.find_by_full_path("group-1/subgroup-1")
    assert_equal namespaces_project_namespaces(:project1_namespace),
                 Namespaces::ProjectNamespace.find_by_full_path("group-1/project-1")
    assert_nil Group.find_by_full_path("group-1/project-1")
  end

  test "#full_name, #full_path and #abbreviated_path are built from the parent before a route exists" do
    group = Group.new(name: "New Child", path: "new-child", parent: groups(:subgroup1))

    assert_nil group.route
    assert_equal "#{groups(:subgroup1).full_name} / New Child", group.full_name
    assert_equal "group-1/subgroup-1/new-child", group.full_path
    assert_equal "g/s/new-child", group.abbreviated_path
  end

  test "#abbreviated_path of a soft deleted namespace is built from its live parent" do
    groups(:subgroup1).destroy!
    group = Group.with_deleted.find(groups(:subgroup1).id)

    assert_nil group.route
    assert_equal "g/subgroup-1", group.abbreviated_path
  end

  test "route path errors are copied to the path attribute without duplicating error kinds" do
    group = Group.new(name: "Duplicate Path", path: "group-1", owner: users(:john_doe))

    assert_not group.valid?
    assert_includes group.errors[:path], I18n.t("errors.messages.taken")
    assert_not group.errors.key?(:'route.path')

    long_group = Group.new(name: "Long Path", path: "a" * 256, owner: users(:john_doe))

    assert_not long_group.valid?
    assert_equal 1, long_group.errors.where(:path, :too_long).size
  end
end

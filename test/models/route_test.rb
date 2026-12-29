# frozen_string_literal: true

require "test_helper"

class RouteTest < ActiveSupport::TestCase
  def setup
    @route = routes(:group_one_route)
  end

  test "valid route" do
    assert @route.valid?
  end

  test "invalid without path" do
    @route.path = nil
    assert_not @route.valid?
  end

  test "invalid without source" do
    @route.source = nil
    assert_not @route.valid?
  end

  test "#inside_path" do
    @subgroup8_route = routes(:subgroup8_route)
    @subgroup9_route = routes(:subgroup9_route)

    assert_includes Route.inside_path(@subgroup8_route.path), @subgroup9_route
  end

  test "#inside_path treats underscores literally" do
    owner = users(:john_doe)
    Group.create!(name: "Under Score", path: "under_score", owner:)
    look_alike = Group.create!(name: "Under X Score", path: "underXscore", owner:)
    look_alike_child = Group.create!(name: "Kid", path: "kid", parent: look_alike, owner:)

    assert_not_includes Route.inside_path("under_score"), look_alike_child.route
  end

  test "#rename_descendants" do
    @subgroup8_route = routes(:subgroup8_route)
    @subgroup9_route = routes(:subgroup9_route)
    old_subgroup9_route_path = @subgroup9_route.path
    old_subgroup9_route_name = @subgroup9_route.name

    @subgroup8_route.update(path: "new-subgroup-8")
    assert_not_equal old_subgroup9_route_path, @subgroup9_route.reload.path

    @subgroup8_route.update(name: "New Subgroup 8")
    assert_not_equal old_subgroup9_route_name, @subgroup9_route.reload.name
  end

  test "#rename_descendants does nothing when neither path nor name changed" do
    descendant = routes(:subgroup9_route)

    assert_no_changes -> { descendant.reload.attributes.slice("path", "name", "updated_at") } do
      routes(:subgroup8_route).save!
    end
  end

  test "#rename_descendants skips descendants without a name when only the name changes" do
    descendant = routes(:subgroup9_route)
    descendant.update_column(:name, nil) # rubocop:disable Rails/SkipsModelValidations

    assert_no_changes -> { descendant.reload.attributes.slice("path", "name", "updated_at") } do
      routes(:subgroup8_route).update!(name: "Renamed Subgroup 8")
    end
  end

  test "split_path_parts" do
    split_paths = routes(:subgroup1_route).split_path_parts
    assert_equal [ "group-1", "group-1/subgroup-1" ], split_paths
  end

  test "split_path_parts returns a single-segment path as its only part" do
    assert_equal [ "group-1" ], routes(:group_one_route).split_path_parts
  end

  test "split_path_parts returns each ancestor path root first, ending with the path itself" do
    route = routes(:project31_namespace_route)

    assert_equal [ "group-12", "group-12/subgroup-12-a", "group-12/subgroup-12-a/subgroup-12-a-a",
                   "group-12/subgroup-12-a/subgroup-12-a-a/project-31" ], route.split_path_parts
    assert_equal Route.where(source: route.source.self_and_ancestors_of_type(
      [ Namespaces::ProjectNamespace.sti_name, Group.sti_name ]
    )).pluck(:path).sort_by(&:length), route.split_path_parts
  end

  test "split_path_parts splits only on slashes and keeps whole segments" do
    assert_equal [ "my_grp", "my_grp/a-b.c_d", "my_grp/a-b.c_d/x.y-z" ],
                 Route.new(path: "my_grp/a-b.c_d/x.y-z").split_path_parts
  end
end

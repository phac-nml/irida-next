# frozen_string_literal: true

require "test_helper"

class GroupTest < ActiveSupport::TestCase
  def setup
    @user = users(:john_doe)
    @group = groups(:group_one)
    @subgroup_one = groups(:subgroup1)
    @group_three = groups(:group_three)
    @group_three_subgroup1 = groups(:subgroup_one_group_three)
    @sample23 = samples(:sample23)
  end

  test "valid group" do
    assert @group.valid?
  end

  test "invalid if parent is not a group" do
    @group.parent = namespaces_user_namespaces(:john_doe_namespace)
    assert_not @group.valid?
    assert_not_nil @group.errors[:parent_id]
  end

  test "valid if namespace is public and parent is nil" do
    @group.public = true
    assert @group.save
    assert_empty @group.errors[:public]
  end

  test "valid with namespace public if parent is public" do
    @group.public = true
    @group.save

    @subgroup_one.public = true
    @subgroup_one.save

    assert_empty @subgroup_one.errors[:public]
  end

  test "invalid with namespace public if parent is private" do
    @subgroup_one.public = true
    @subgroup_one.save

    assert_not_nil @subgroup_one.errors[:public]
  end

  test "invalid if more than 9 ancestors" do
    @subgroup = Group.new(name: "Subgroup 10", path: "subgroup-10", parent_id: groups(:subgroup9).id, owner: @user)
    assert_not @subgroup.valid?, "subgroup is invalid with more than 9 ancestors"
    assert_not_nil @subgroup.errors[:parent_id], "no validation error for parent"
  end

  test "#ancestors" do
    assert_equal [ @group ], @subgroup_one.ancestors
  end

  test "#ancestor_ids" do
    assert_equal [ @group.id ], @subgroup_one.ancestor_ids.pluck(:id)
  end

  test "#self_and_ancestors" do
    assert_includes @subgroup_one.self_and_ancestors, @subgroup_one
    assert_includes @subgroup_one.self_and_ancestors, @group
    assert_equal 2, @subgroup_one.self_and_ancestors.count
  end

  test "#descendants" do
    assert_includes @group_three.descendants, groups(:subgroup_one_group_three)
    assert_equal 1, @group_three.descendants.count
  end

  test "#self_and_descendants" do
    assert_includes @group_three.self_and_descendants, @group_three
    assert_includes @group_three.self_and_descendants, groups(:subgroup_one_group_three)
    assert_equal 2, @group_three.self_and_descendants.count
  end

  test "#human_name" do
    assert_equal @group.route.name, @group.human_name
  end

  test "#group_namespace?" do
    assert @group.group_namespace?
  end

  test "#project_namespace?" do
    assert_not @group.project_namespace?
  end

  test "#user_namespace?" do
    assert_not @group.user_namespace?
  end

  test "#owner_required?" do
    assert_not @group.owner_required?
  end

  test "#validate_type" do
    assert_nil @group.validate_type
  end

  test "#validate_parent_type" do
    assert_nil @group.validate_parent_type
  end

  test "#full_name" do
    assert_equal @group.route.name, @group.full_name
  end

  test "#full_path" do
    assert_equal @group.route.path, @group.full_path
  end

  test "#parent_full_path and #parent_full_name are derived from the route without loading the parent" do
    subgroup = Group.includes(:route).find(@subgroup_one.id)
    expected_path = @group.full_path
    expected_name = @group.full_name

    assert_no_queries do
      assert_equal expected_path, subgroup.parent_full_path
      assert_equal expected_name, subgroup.parent_full_name
    end
    assert_not subgroup.association(:parent).loaded?
  end

  test "#parent_full_name handles a parent name containing the route separator" do
    @group.update!(name: "Group / One")

    assert_equal "Group / One", @subgroup_one.reload.parent_full_name
  end

  test "#parent_full_path and #parent_full_name fall back to the parent when the route is stale" do
    @subgroup_one.path = "renamed-subgroup"
    @subgroup_one.name = "Renamed Subgroup"

    assert_equal @group.full_path, @subgroup_one.parent_full_path
    assert_equal @group.full_name, @subgroup_one.parent_full_name
  end

  test "#parent_full_path and #parent_full_name are nil without a parent" do
    assert_nil @group.parent_full_path
    assert_nil @group.parent_full_name
  end

  test "#abbreviated_path" do
    assert_equal "g/subgroup-1", @subgroup_one.abbreviated_path
  end

  test "#abbreviated_path with nested group" do
    assert_equal "g/s/s/s/s/s/s/s/s/subgroup-9", groups(:subgroup9).abbreviated_path
  end

  test "#destroy removes descendant groups, project namespaces, projects, and members" do
    self_and_descendants_count = @group_three.self_and_descendants.count
    project_namespaces = Namespaces::ProjectNamespace.where(parent: @group_three.self_and_descendants)
    projects_count = project_namespaces.count
    members_count = Member.where(namespace: @group_three.self_and_descendants).count +
                    Member.where(namespace: project_namespaces).count
    assert_difference(
      -> { Group.count } => (self_and_descendants_count * -1),
      -> { Namespaces::ProjectNamespace.count } => (projects_count * -1),
      -> { Project.count } => (projects_count * -1),
      -> { Member.count } => (members_count * -1)
    ) do
      @group_three.destroy
    end
  end

  test "#destroy removes descendant groups, project namespaces, projects, and members, then they are restored" do
    self_and_descendants_count = @group_three.self_and_descendants.count
    project_namespaces = Namespaces::ProjectNamespace.where(parent: @group_three.self_and_descendants)
    projects_count = project_namespaces.count
    members_count = Member.where(namespace: @group_three.self_and_descendants).count +
                    Member.where(namespace: project_namespaces).count
    assert_difference(
      -> { Group.count } => (self_and_descendants_count * -1),
      -> { Namespaces::ProjectNamespace.count } => (projects_count * -1),
      -> { Project.count } => (projects_count * -1),
      -> { Member.count } => (members_count * -1)
    ) do
      @group_three.destroy
    end

    assert_difference(
      -> { Group.count } => self_and_descendants_count,
      -> { Namespaces::ProjectNamespace.count } => projects_count,
      -> { Project.count } => projects_count,
      -> { Member.count } => members_count
    ) do
      Group.restore(@group_three.id, recursive: true)
    end
  end

  test "get ancestor namespace_group_links for subgroup" do
    subgroup2 = groups(:subgroup2)

    group_group_link1 = namespace_group_links(:namespace_group_link5)

    group_group_link2 = namespace_group_links(:namespace_group_link6)

    group_group_link3 = namespace_group_links(:namespace_group_link7)

    group_group_links = subgroup2.shared_with_group_links.of_ancestors

    assert_equal 4, group_group_links.count

    assert group_group_links.include?(group_group_link1)
    assert group_group_links.include?(group_group_link2)
    assert group_group_links.include?(namespace_group_links(:namespace_group_link2))
    assert group_group_links.include?(namespace_group_links(:namespace_group_link14))
    assert_not group_group_links.include?(group_group_link3)
  end

  test "get self and ancestor namespace_group_links for subgroup" do
    subgroup2 = groups(:subgroup2)

    group_group_link1 = namespace_group_links(:namespace_group_link5)

    group_group_link2 = namespace_group_links(:namespace_group_link6)

    group_group_link3 = namespace_group_links(:namespace_group_link7)

    group_group_links = subgroup2.shared_with_group_links.of_ancestors_and_self

    assert_equal 5, group_group_links.count

    assert group_group_links.include?(group_group_link1)
    assert group_group_links.include?(group_group_link2)
    assert group_group_links.include?(group_group_link3)
    assert group_group_links.include?(namespace_group_links(:namespace_group_link2))
    assert group_group_links.include?(namespace_group_links(:namespace_group_link14))
  end

  test "group should have metadata summary with metadata fields and their counts from projects within" do
    expected_metadata_summary = @group.metadata_summary
    actual_metadata_summary = {}

    group_project_namespaces = @group.project_namespaces
    group_project_namespaces.each do |gpn|
      actual_metadata_summary.merge!(gpn.metadata_summary) { |_key, old_value, new_value| old_value + new_value }
    end

    assert_equal expected_metadata_summary, actual_metadata_summary
  end

  test "group has a puid" do
    assert @group.has_attribute?(:puid)
  end

  test "#model_prefix" do
    assert_equal "GRP", Group.model_prefix
  end

  test "#metadata_summary" do
    assert_includes @group.metadata_fields, "metadata field with spaces"
    assert_includes @group.metadata_fields, "metadatafield1"
    assert_includes @group.metadata_fields, "metadatafield2"
    assert_includes @group.metadata_fields, "unique.metadata.field"
    assert_equal 4, @group.metadata_fields.count
  end

  test "#metadata_summary incorporates fields from shared groups" do
    assert_includes groups(:david_doe_group_four).metadata_fields, "metadata field with spaces"
    assert_includes groups(:david_doe_group_four).metadata_fields, "metadatafield1"
    assert_includes groups(:david_doe_group_four).metadata_fields, "metadatafield2"
    assert_includes groups(:david_doe_group_four).metadata_fields, "unique.metadata.field"
    assert_equal 4, groups(:david_doe_group_four).metadata_fields.count
  end

  test "#metadata_summary incorporates fields from shared projects" do
    assert_includes groups(:group_alpha).metadata_fields, "metadatafield1"
    assert_includes groups(:group_alpha).metadata_fields, "metadatafield2"
    assert_equal 2, groups(:group_alpha).metadata_fields.count
  end

  test "#has_samples" do
    assert @group.has_samples?
  end

  test "has_samples should return true for a group with only samples shared from other groups" do
    group = groups(:group_kilo)
    assert group.has_samples?
  end

  test "has_samples should return false for a group with no direct or shared samples" do
    group = groups(:group_two)
    assert_not group.has_samples?
  end

  test "group with no samples should have aggregated_samples_count equal to shared groups samples_count" do
    group = groups(:group_kilo)
    shared_group = groups(:group_twelve)

    assert_equal 0, group.samples_count
    assert_equal 4, shared_group.samples_count
    assert_equal shared_group.samples_count, group.aggregated_samples_count
  end

  test "group with nothing being shared to, aggregated_samples_count should equal samples_count" do
    group12 = groups(:group_twelve)

    assert_equal 4, group12.samples_count
    assert_equal group12.samples_count, group12.aggregated_samples_count
  end

  test "aggregated_samples_count should equal samples_count plus samples_counts of groups and projects shared to it" do
    group_alpha = groups(:group_alpha)
    shared_group = groups(:group_charlie)
    shared_project = projects(:projectBravo)
    group_alpha_samples_count = group_alpha.samples_count
    shared_group_samples_count = shared_group.samples_count
    shared_project_samples_count = shared_project.samples.size
    aggregated_samples_count = group_alpha_samples_count + shared_group_samples_count + shared_project_samples_count

    assert_equal 2, group_alpha_samples_count
    assert_equal 1, shared_group_samples_count
    assert_equal 1, shared_project_samples_count
    assert_equal aggregated_samples_count, group_alpha.aggregated_samples_count
  end

  test "group with a subproject as a shared project should not include subproject twice in aggregated_samples_count" do
    group = groups(:group_india)

    assert_equal 3, group.samples_count
    assert_equal group.samples_count, group.aggregated_samples_count
  end

  test "group with a subgroup as a shared group should not include subgroup twice in aggregated_samples_count" do
    group = groups(:group_juliett)

    assert_equal 3, group.samples_count
    assert_equal group.samples_count, group.aggregated_samples_count
  end

  test "aggregated_samples_count should not include shared projects that are descendants of groups in shared groups" do
    assert_equal 8, groups(:group_five).aggregated_samples_count
  end

  test "aggregated_samples_count should not include shared groups that are descendants of groups in shared groups" do
    group = groups(:group_lima)
    shared_group = groups(:group_twelve)

    assert_equal 0, group.samples_count
    assert_equal 4, shared_group.samples_count
    assert_equal shared_group.samples_count, group.aggregated_samples_count
  end

  test "shared group is an ancestor, aggregated_samples_count should not include ones own samples_count twice" do
    group = groups(:subgroup_mike_a)
    shared_group = groups(:group_mike)

    assert_equal 2, group.samples_count
    assert_equal 6, shared_group.samples_count
    assert_equal shared_group.samples_count, group.aggregated_samples_count
  end

  test "shared project is in an ancestor group, should include it in aggregated_samples_count" do
    group = groups(:subgroup_mike_a_a)
    shared_project = projects(:projectMike)

    assert_equal 0, group.samples_count
    assert_equal 2, shared_project.samples.size
    assert_equal shared_project.samples.size, group.aggregated_samples_count
  end

  test "aggregated_samples_count should include projects and groups shared with descendants" do
    group = groups(:group_oscar)
    subgroup = groups(:subgroup_oscar_a)

    assert_equal 0, group.samples_count
    assert_equal 0, subgroup.samples_count
    assert_equal 3, subgroup.aggregated_samples_count
    assert_equal subgroup.aggregated_samples_count, group.aggregated_samples_count
  end

  test "aggregated_samples_count should not include shared projects/groups of shared groups" do
    group = groups(:group_papa)
    subgroup = groups(:subgroup_papa_a)
    shared_group = groups(:group_lima)

    assert_equal 0, group.samples_count
    assert_equal 0, shared_group.samples_count
    assert_equal 4, shared_group.aggregated_samples_count
    assert_equal 0, subgroup.samples_count
    assert_equal 0, subgroup.aggregated_samples_count
    assert_equal subgroup.aggregated_samples_count, group.aggregated_samples_count
  end

  test "group with expired links should not include those samples to aggregated_samples_count" do
    group = groups(:subgroup_mike_b)
    shared_group = groups(:group_twelve)

    assert_equal 2, group.samples_count
    assert_equal 4, shared_group.samples_count
    assert_equal group.samples_count, group.aggregated_samples_count
  end

  test "samples_count for each group fixture should be correct" do
    # If you've added samples to fixtures, update the sample_count to the corresponding project/groups
    Group.find_each do |group|
      current_samples_count = group.samples_count
      expected_samples_count = Project.joins(:namespace).where(namespace: { parent_id: group.self_and_descendants })
                                      .select(:samples_count).pluck(:samples_count).sum

      assert_equal current_samples_count, expected_samples_count
    end
  end

  test "aggregated_samples_count excludes projects shared through an expired link" do
    group = create_group("Expired Recipient")
    shared_project = create_project("Expired Shared", parent: create_group("Expired Source"), samples_count: 5)
    link = share(shared_project.namespace, with: group)

    assert_equal 5, group.aggregated_samples_count

    link.update_column(:expires_at, 1.day.ago) # rubocop:disable Rails/SkipsModelValidations

    assert_equal 0, fresh(group).aggregated_samples_count
    assert_equal({ group.id => 0 }, Group.aggregated_samples_counts([ fresh(group) ]))
  end

  test "aggregated_samples_count excludes projects shared through a no access or soft-deleted link" do
    group = create_group("Link Recipient")
    source = create_group("Link Source")
    no_access = create_project("No Access Shared", parent: source, samples_count: 2)
    removed = create_project("Removed Link Shared", parent: source, samples_count: 3)
    share(no_access.namespace, with: group)
      .update_column(:group_access_level, Member::AccessLevel::NO_ACCESS) # rubocop:disable Rails/SkipsModelValidations
    share(removed.namespace, with: group).destroy!

    assert_equal 0, fresh(group).aggregated_samples_count
    assert_equal({ group.id => 0 }, Group.aggregated_samples_counts([ fresh(group) ]))
  end

  test "aggregated_samples_count excludes soft-deleted shared projects and projects in soft-deleted shared groups" do
    group = create_group("Deleted Recipient")
    source = create_group("Deleted Source")
    deleted_project = create_project("Deleted Shared", parent: source, samples_count: 4)
    kept_project = create_project("Kept Shared", parent: source, samples_count: 1)
    share(deleted_project.namespace, with: group)
    share(kept_project.namespace, with: group)
    shared_group = create_group("Deleted Shared Group")
    create_project("In Deleted Shared Group", parent: shared_group, samples_count: 7)
    share(shared_group, with: group)

    assert_equal 12, fresh(group).aggregated_samples_count

    deleted_project.destroy!
    shared_group.destroy!

    assert Project.with_deleted.find(deleted_project.id).deleted?
    assert_equal 1, fresh(group).aggregated_samples_count
    assert_equal({ group.id => 1 }, Group.aggregated_samples_counts([ fresh(group) ]))
  end

  test "aggregated_samples_count ignores links from a soft-deleted subgroup" do
    group = create_group("Subgroup Deleted Parent")
    subgroup = create_group("Subgroup Deleted Child", parent: group)
    shared_project = create_project("Subgroup Deleted Shared", parent: create_group("Subgroup Deleted Source"),
                                                               samples_count: 6)
    share(shared_project.namespace, with: subgroup)

    assert_equal 6, fresh(group).aggregated_samples_count

    subgroup.destroy!

    assert_equal 0, fresh(group).aggregated_samples_count
    assert_equal({ group.id => 0 }, Group.aggregated_samples_counts([ fresh(group) ]))
  end

  test "aggregated_samples_count includes links on deeply nested subgroups for every ancestor" do
    root = create_group("Deep Root")
    child = create_group("Deep Child", parent: root)
    grandchild = create_group("Deep Grandchild", parent: child)
    great_grandchild = create_group("Deep Great Grandchild", parent: grandchild)
    sibling = create_group("Deep Sibling", parent: root)
    shared_project = create_project("Deep Shared", parent: create_group("Deep Source"), samples_count: 3)
    share(shared_project.namespace, with: great_grandchild)

    [ root, child, grandchild, great_grandchild ].each do |group|
      assert_equal 3, fresh(group).aggregated_samples_count, "expected shared samples for #{group.path}"
    end
    assert_equal 0, fresh(sibling).aggregated_samples_count

    groups = [ root, child, grandchild, great_grandchild, sibling ].map { |group| fresh(group) }
    expected = groups.to_h { |group| [ group.id, group.id == sibling.id ? 0 : 3 ] }

    assert_equal expected, Group.aggregated_samples_counts(groups)
  end

  test "aggregated_samples_count counts a project shared with a group and its descendant once" do
    group = create_group("Double Parent")
    subgroup = create_group("Double Child", parent: group)
    source = create_group("Double Source")
    shared_project = create_project("Double Shared", parent: source, samples_count: 4)
    share(shared_project.namespace, with: group)
    share(shared_project.namespace, with: subgroup)
    share(source, with: subgroup)

    assert_equal 4, fresh(group).aggregated_samples_count
    assert_equal 4, fresh(subgroup).aggregated_samples_count
    assert_equal({ group.id => 4, subgroup.id => 4 },
                 Group.aggregated_samples_counts([ fresh(group), fresh(subgroup) ]))
  end

  test "aggregated_samples_count is zero for a group without samples or links" do
    group = create_group("Empty Group")

    assert_equal 0, group.aggregated_samples_count
    assert_equal({ group.id => 0 }, Group.aggregated_samples_counts([ group ]))
  end

  test "aggregated_samples_count uses a preloaded zero without querying" do
    group = create_group("Preloaded Empty Group")
    group.preload_counts(subgroups: 0, project_namespaces: 0, aggregated_samples: 0)

    assert_no_queries do
      assert_equal 0, group.aggregated_samples_count
    end
  end

  test "aggregated_samples_counts returns an empty hash for no groups" do
    assert_no_queries do
      assert_equal({}, Group.aggregated_samples_counts([]))
    end
  end

  test "aggregated_samples_counts matches per-group aggregated_samples_count for a page of groups" do
    page = Group.order(:id).limit(25).to_a
    outside_page = Group.where.not(id: page.map(&:id)).first

    counts = Group.aggregated_samples_counts(page)

    assert_equal page.map(&:id).sort, counts.keys.sort
    assert_not counts.key?(outside_page.id) if outside_page
    page.each do |group|
      assert_equal main_aggregated_samples_count(group), counts[group.id], "batched mismatch for #{group.full_path}"
      assert_equal main_aggregated_samples_count(group), fresh(group).aggregated_samples_count,
                   "per-group mismatch for #{group.full_path}"
    end
  end

  test "aggregated_samples_counts matches per-group aggregated_samples_count for groups with shared samples" do
    page = %i[group_alpha group_five group_kilo group_lima group_oscar subgroup_oscar_a group_papa subgroup_mike_a
              subgroup_mike_a_a subgroup_mike_b group_india group_juliett group_two].map { |name| groups(name) }

    counts = Group.aggregated_samples_counts(page)

    assert_equal page.map(&:id).sort, counts.keys.sort
    assert_not counts.key?(@group.id)
    page.each do |group|
      assert_equal main_aggregated_samples_count(group), counts[group.id], "batched mismatch for #{group.full_path}"
      assert_equal main_aggregated_samples_count(group), fresh(group).aggregated_samples_count,
                   "per-group mismatch for #{group.full_path}"
    end
  end

  private

  def create_group(name, parent: nil)
    Group.create!(name: "Aggregated #{name}", path: "aggregated-#{name.parameterize}", parent:, owner: @user)
  end

  def create_project(name, parent:, samples_count:)
    project = Project.create!(creator: @user,
                              namespace_attributes: { name: "Aggregated #{name}", path: "aggregated-#{name.parameterize}",
                                                      parent:, owner: @user })
    project.update_column(:samples_count, samples_count) # rubocop:disable Rails/SkipsModelValidations
    project
  end

  def share(namespace, with:)
    NamespaceGroupLink.create!(namespace:, group: with, group_access_level: Member::AccessLevel::ANALYST)
  end

  # Reference copy of the pre-batching implementation from main.
  def main_aggregated_samples_count(group)
    project_type = Namespaces::ProjectNamespace.sti_name
    active_shared_namespaces = Namespace.where(
      id: NamespaceGroupLink.not_expired.with_access.where(group_id: group.self_and_descendant_ids).select(:namespace_id)
    ).self_and_descendants.where(type: [ project_type ])
                                        .where.not(id: group.self_and_descendants_of_type([ project_type ]).ids)

    group.samples_count + Project.where(namespace_id: active_shared_namespaces.select(:id)).sum(:samples_count)
  end

  def fresh(group)
    Group.find(group.id)
  end
end

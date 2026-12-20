# frozen_string_literal: true

require "test_helper"

class NamespaceTest < ActiveSupport::TestCase
  test "cannot create with nil type" do
    namespace = Namespace.new(name: "base", path: "base")
    assert_raises NotImplementedError do
      assert_not namespace.valid?, "namespace is valid without a type"
      assert_not_nil namespace.errors[:type], "no validation error for type present"
    end
  end

  test "#self_and_ancestors when collection is empty" do
    assert_equal [], Namespace.none.self_and_ancestors
  end

  test "#self_and_ancestors when collection is non empty" do
    assert (Group.where(id: groups(:group_one).id).self_and_ancestors - Group.where(id: [
      groups(:group_one)
    ].map(&:id))).empty?
  end

  test "#self_and_ancestors includes every ancestor of a nested namespace" do
    deep_group = groups(:subgroup_twelve_a_a)
    expected_ids = [ groups(:group_twelve), groups(:subgroup_twelve_a), deep_group ].map(&:id).sort
    relation = Group.where(id: deep_group.id)

    assert_equal expected_ids, relation.self_and_ancestors.pluck(:id).sort
    assert_equal expected_ids, relation.self_and_ancestor_ids.pluck(:id).sort
    assert_equal deep_group.self_and_ancestors.pluck(:id).sort, relation.self_and_ancestors.pluck(:id).sort
  end

  test "#self_and_ancestors returns the union of ancestors for multiple namespaces" do
    deep_groups = [ groups(:subgroup_twelve_a_a), groups(:group_ten) ]
    expected_ids = [
      groups(:group_twelve), groups(:subgroup_twelve_a), groups(:subgroup_twelve_a_a),
      groups(:group_nine), groups(:subgroup_one_group_nine), groups(:group_ten)
    ].map(&:id).sort
    relation = Group.where(id: deep_groups.map(&:id))

    assert_equal expected_ids, relation.self_and_ancestors.pluck(:id).sort
    assert_equal expected_ids, relation.self_and_ancestor_ids.pluck(:id).sort
    assert_equal deep_groups.flat_map { |g| g.self_and_ancestors.pluck(:id) }.uniq.sort,
                 relation.self_and_ancestors.pluck(:id).sort
  end

  test "#self_and_ancestors includes group and user namespace ancestors of project namespaces" do
    namespaces = [
      namespaces_project_namespaces(:project1_namespace),
      namespaces_project_namespaces(:john_doe_project2_namespace)
    ]
    expected_ids = [
      groups(:group_one), namespaces_user_namespaces(:john_doe_namespace), *namespaces
    ].map(&:id).sort
    relation = Namespace.where(id: namespaces.map(&:id))

    assert_equal expected_ids, relation.self_and_ancestors.pluck(:id).sort
  end

  test "#self_and_ancestors handles overlapping routes" do
    namespaces = [ groups(:group_one), namespaces_project_namespaces(:project1_namespace) ]
    relation = Namespace.where(id: namespaces.map(&:id))

    assert_equal namespaces.flat_map { |namespace| namespace.self_and_ancestors.pluck(:id) }.uniq.sort,
                 relation.self_and_ancestors.pluck(:id).sort
  end

  test "#self_and_decendants when collection is empty" do
    assert_equal [], Namespace.none.self_and_descendants
  end

  test "#self_and_descendants when collection is non empty" do
    assert (Group.where(id: groups(:group_three).id).self_and_descendants - Group.where(id: [
      groups(:group_three), groups(:subgroup_one_group_three)
    ].map(&:id))).empty?
  end

  test "#without_descendants when collection is empty" do
    assert_equal [], Namespace.none.without_descendants
  end

  test "#without_descendants when collection has one item" do
    assert (Group.where(id: groups(:group_three).id).without_descendants - Group.where(id: [
      groups(:group_three)
    ].map(&:id))).empty?
  end

  test "#without_descendants when collection has no related items" do
    assert (Group.where(id: [ groups(:group_two).id,
                             groups(:group_three).id ]).without_descendants - Group.where(id: [
                               groups(:group_two), groups(:group_three)
                             ].map(&:id))).empty?
  end

  test "#without_descendants when collection has related items" do
    assert (Group.where(id: [ groups(:group_one).id,
                             groups(:group_three).id ]).self_and_descendants.without_descendants - Group.where(id: [
                               groups(:group_one), groups(:group_three)
                             ].map(&:id))).empty?
  end

  test "subtract_from_metadata_summary_count with valid metadata" do
    project29 = namespaces_project_namespaces(:project29_namespace)
    sample32 = samples(:sample32)
    old_namespaces = project29.self_and_ancestors_of_type([ Namespaces::ProjectNamespace.sti_name, Group.sti_name ])

    assert_equal 1, project29["metadata_summary"]["metadatafield1"]
    assert_equal 1, project29["metadata_summary"]["metadatafield2"]

    Namespace.subtract_from_metadata_summary_count(old_namespaces, sample32.metadata, true)

    assert_nil project29.reload["metadata_summary"]["metadatafield1"]
    assert_nil project29.reload["metadata_summary"]["metadatafield2"]
  end

  test "add_to_metadata_summary_count with valid metadata" do
    project1 = namespaces_project_namespaces(:project1_namespace)
    sample32 = samples(:sample32)

    new_namespaces = project1.self_and_ancestors_of_type([ Namespaces::ProjectNamespace.sti_name, Group.sti_name ])

    assert_equal 10, project1["metadata_summary"]["metadatafield1"]
    assert_equal 35, project1["metadata_summary"]["metadatafield2"]
    assert_equal 633, project1.parent["metadata_summary"]["metadatafield1"]
    assert_equal 106, project1.parent["metadata_summary"]["metadatafield2"]

    Namespace.add_to_metadata_summary_count(new_namespaces, sample32.metadata, true)

    assert_equal 11, project1.reload["metadata_summary"]["metadatafield1"]
    assert_equal 36, project1.reload["metadata_summary"]["metadatafield2"]
    assert_equal 634, project1.parent.reload["metadata_summary"]["metadatafield1"]
    assert_equal 107, project1.parent.reload["metadata_summary"]["metadatafield2"]
  end

  test "add_to_metadata_summary_count with empty metadata" do
    project1 = namespaces_project_namespaces(:project1_namespace)
    sample32 = samples(:sample32)
    sample32.metadata = {}
    sample32.metadata_provenance = {}
    sample32.save

    new_namespaces = project1.self_and_ancestors_of_type([ Namespaces::ProjectNamespace.sti_name, Group.sti_name ])

    assert_no_changes -> { project1.reload.metadata_summary } do
      assert_no_changes -> { project1.parent.reload.metadata_summary } do
        Namespace.add_to_metadata_summary_count(new_namespaces, sample32.metadata, true)
      end
    end
  end

  test "subtract_from_metadata_summary_count with empty metadata" do
    project29 = namespaces_project_namespaces(:project29_namespace)
    sample32 = samples(:sample32)
    sample32.metadata = {}
    sample32.metadata_provenance = {}
    sample32.save

    old_namespaces = project29.self_and_ancestors_of_type([ Namespaces::ProjectNamespace.sti_name, Group.sti_name ])

    assert_no_changes -> { project29.reload.metadata_summary } do
      assert_no_changes -> { project29.parent.reload.metadata_summary } do
        Namespace.subtract_from_metadata_summary_count(old_namespaces, sample32.metadata, true)
      end
    end
  end

  test "#common_group_ancestor_ids with overlapping ancestors" do
    old_parent = groups(:subgroup_twelve_a_a)
    new_parent = groups(:subgroup_twelve_b)

    common_group_ids = Namespace.common_group_ancestor_ids(old_parent, new_parent)

    assert_equal [ groups(:group_twelve).id ], common_group_ids
  end

  test "#common_group_ancestor_ids with nil old parent" do
    new_parent = groups(:subgroup_twelve_b)

    common_group_ids = Namespace.common_group_ancestor_ids(nil, new_parent)

    assert_equal [], common_group_ids
  end

  test "#common_group_ancestor_ids with non-overlapping ancestors" do
    old_parent = groups(:subgroup_twelve_a_a)
    new_parent = groups(:group_two)

    common_group_ids = Namespace.common_group_ancestor_ids(old_parent, new_parent)

    assert_equal [], common_group_ids
  end

  test "#propagate_samples_count_delta skips except_group_ancestor_ids" do
    namespace = namespaces_project_namespaces(:project31_namespace)
    excluded_group_id = groups(:group_twelve).id

    Group.expects(:increment_counter).with(:samples_count, groups(:subgroup_twelve_a_a).id, by: 1).once
    Group.expects(:increment_counter).with(:samples_count, groups(:subgroup_twelve_a).id, by: 1).once
    Group.expects(:increment_counter).with(:samples_count, excluded_group_id, by: 1).never

    namespace.propagate_samples_count_delta(1, except_group_ancestor_ids: [ excluded_group_id ])
  end

  test "#transfer_samples_count_delta updates only non-common ancestors" do
    old_parent = groups(:subgroup_twelve_a_a)
    new_parent = groups(:subgroup_twelve_b)
    sample_count = 2

    Group.expects(:decrement_counter).with(:samples_count, groups(:subgroup_twelve_a_a).id, by: sample_count).once
    Group.expects(:decrement_counter).with(:samples_count, groups(:subgroup_twelve_a).id, by: sample_count).once
    Group.expects(:decrement_counter).with(:samples_count, groups(:group_twelve).id, by: sample_count).never

    Group.expects(:increment_counter).with(:samples_count, groups(:subgroup_twelve_b).id, by: sample_count).once
    Group.expects(:increment_counter).with(:samples_count, groups(:group_twelve).id, by: sample_count).never

    Namespace.transfer_samples_count_delta(old_parent, new_parent, sample_count)
  end

  test "route-based traversal matches mixed-case paths, including after a case-only rename" do
    owner = users(:john_doe)
    parent = Group.create!(name: "Case Parent", path: "Case-Parent", owner:)
    child = Group.create!(name: "Case Child", path: "Case-Child", parent:, owner:)
    grandchild = Group.create!(name: "Case Grandchild", path: "cAsE-gRaNdChIlD", parent: child, owner:)

    assert_equal "Case-Parent/Case-Child/cAsE-gRaNdChIlD", grandchild.full_path
    assert_equal [ parent, child, grandchild ].map(&:id).sort, parent.self_and_descendant_ids.pluck(:id).sort
    assert_equal [ parent, child, grandchild ].map(&:id).sort,
                 Group.where(id: parent.id).self_and_descendant_ids.pluck(:id).sort
    assert_equal [ parent, child, grandchild ].map(&:id).sort, grandchild.self_and_ancestor_ids.pluck(:id).sort
    assert_equal [ parent.id ], Group.where(id: [ parent, child, grandchild ]).without_descendants.pluck(:id)

    parent.update!(path: "case-parent")

    assert_equal "case-parent/Case-Child/cAsE-gRaNdChIlD", grandchild.reload.full_path
    assert_equal [ parent, child, grandchild ].map(&:id).sort, parent.reload.self_and_descendant_ids.pluck(:id).sort
    assert_equal [ parent, child, grandchild ].map(&:id).sort, grandchild.self_and_ancestor_ids.pluck(:id).sort
  end

  test "route-based traversal treats underscores in paths literally, not as LIKE wildcards" do
    owner = users(:john_doe)
    target = Group.create!(name: "Under Score", path: "under_score", owner:)
    target_child = Group.create!(name: "Kid", path: "kid", parent: target, owner:)
    look_alike = Group.create!(name: "Under X Score", path: "underXscore", owner:)
    look_alike_child = Group.create!(name: "Kid", path: "kid", parent: look_alike, owner:)

    assert_equal [ target, target_child ].map(&:id).sort, target.self_and_descendant_ids.pluck(:id).sort
    assert_equal [ target, target_child ].map(&:id).sort,
                 Group.where(id: target.id).self_and_descendant_ids.pluck(:id).sort
    assert_equal [ look_alike, look_alike_child ].map(&:id).sort,
                 look_alike_child.self_and_ancestor_ids.pluck(:id).sort
    assert_equal [ target, look_alike_child ].map(&:id).sort,
                 Group.where(id: [ target, look_alike_child ]).without_descendants.pluck(:id).sort
  end

  test "destroying and restoring project namespace with nil samples_count does not raise an error" do
    project_namespace = namespaces_project_namespaces(:john_doe_project3_namespace)
    project_namespace.update_column(:samples_count, nil) # rubocop:disable Rails/SkipsModelValidations

    assert_nothing_raised do
      project_namespace.destroy
    end

    assert_nothing_raised do
      Namespace.restore(project_namespace.id, recursive: true)
    end
  end

  test "class-level self_and_descendants matches the per-row LIKE join it replaced" do
    owner = users(:john_doe)
    root = Group.create!(name: "Parity Root", path: "Parity-Root", owner:)
    groups = {}
    kids = {}
    %w[group-1 group-10 abc abc-d abc.d abc_d abcXd].each do |path|
      groups[path] = Group.create!(name: path, path:, parent: root, owner:)
      kids[path] = Group.create!(name: "kid", path: "kid", parent: groups[path], owner:)
    end
    Group.create!(name: "parity-root-x", path: "parity-root-x", owner:)
    deep = (1..8).reduce(groups["abc_d"]) { |parent, depth| Group.create!(name: "deep#{depth}", path: "deep#{depth}", parent:, owner:) }

    deleted = Group.create!(name: "gone", path: "gone", parent: root, owner:)
    deleted_child = Group.create!(name: "kid", path: "kid", parent: deleted, owner:)
    deleted.destroy!
    recreated = Group.create!(name: "gone", path: "gone", parent: root, owner:)
    kids["group-1"].route.update_column(:deleted_at, Time.current) # rubocop:disable Rails/SkipsModelValidations
    kids["abc.d"].update_column(:deleted_at, Time.current) # rubocop:disable Rails/SkipsModelValidations

    assert_equal [ groups["abc"], kids["abc"] ].map(&:id).sort, Group.where(id: groups["abc"]).self_and_descendant_ids.pluck(:id).sort
    assert_equal [ groups["group-1"].id ], Group.where(id: groups["group-1"]).self_and_descendant_ids.pluck(:id)

    assert_self_and_descendants_parity = lambda do
      inputs = {
        "empty" => Namespace.where(id: []),
        "overlapping subtrees" => Namespace.where(id: [ root, groups["abc"], deep, kids["abcXd"] ]),
        "prefix siblings" => Group.where(id: [ groups["group-1"], groups["abc"] ]),
        "soft-deleted input" => Namespace.with_deleted.where(id: [ deleted, deleted_child, recreated, kids["abc.d"] ]),
        "all groups" => Group.all,
        "all namespaces" => Namespace.all,
        "shared namespaces" => Namespace.where(id: NamespaceGroupLink.select(:namespace_id)),
        "user namespace" => Namespace.where(id: owner.namespace)
      }
      Namespace.with_deleted.find_each { |namespace| inputs[namespace.full_path] = Namespace.with_deleted.where(id: namespace) }

      inputs.each do |label, input|
        assert_equal legacy_self_and_descendant_ids(input), input.self_and_descendant_ids.pluck(:id).sort, label
      end
    end

    assert_self_and_descendants_parity.call
    root.update!(path: "parity-root")
    assert_self_and_descendants_parity.call
  end

  private

  # The pre-optimization query: a per-row `LIKE` pattern join that no index can serve.
  def legacy_self_and_descendant_ids(relation)
    relation.klass.unscoped.joins(:route).where(<<~SQL.squish, relation.select(:id)).pluck(:id).sort
      routes.id IN (
        SELECT DISTINCT descendant_routes.id FROM routes
        LEFT OUTER JOIN routes descendant_routes
          ON (descendant_routes.id = routes.id
              OR descendant_routes.path LIKE CONCAT(REPLACE(routes.path, '_', '\\_'), '/%'))
        WHERE routes.source_type = 'Namespace' AND routes.source_id IN (?) AND routes.deleted_at IS NULL)
    SQL
  end
end

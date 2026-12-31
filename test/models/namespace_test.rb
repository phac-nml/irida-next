# frozen_string_literal: true

require "test_helper"

class NamespaceTest < ActiveSupport::TestCase
  test "cannot create with nil type" do
    namespace = Namespace.new(name: "base", path: "base")

    assert_raises(NotImplementedError) { namespace.valid? }

    namespace.validate_type
    assert_includes namespace.errors[:type], "Namespace is not allowed to be directly created"
  end

  test ".sti_class_for maps known type names and falls back to Namespace" do
    assert_equal Group, Namespace.sti_class_for(Group.sti_name)
    assert_equal Namespaces::ProjectNamespace, Namespace.sti_class_for(Namespaces::ProjectNamespace.sti_name)
    assert_equal Namespaces::UserNamespace, Namespace.sti_class_for(Namespaces::UserNamespace.sti_name)
    assert_equal Namespace, Namespace.sti_class_for("Unknown")
  end

  test ".by_path finds a namespace by path case-insensitively" do
    assert_equal groups(:group_one), Namespace.by_path("GROUP-1")
    assert_nil Namespace.by_path("does-not-exist")
  end

  test "ransack filters by allow-listed attributes and ignores associations" do
    group = groups(:group_one)

    assert_includes Namespace.ransack(name_eq: group.name).result, group
    assert_equal Namespace.count, Namespace.ransack(route_path_eq: "no-such-path").result.count
  end

  test "#to_param is the full path" do
    assert_equal "group-1/subgroup-1", groups(:subgroup1).to_param
  end

  test "#children_allowed? is false for project namespaces" do
    assert_not namespaces_project_namespaces(:project1_namespace).children_allowed?
  end

  # NOTE: children_allowed? has no callers and its result looks inverted relative to its name (true only for
  # deeply nested groups). These tests pin the current behaviour rather than endorse it.
  test "#children_allowed? compares the ancestor count with the maximum nesting depth" do
    assert_not groups(:group_one).children_allowed?
    assert groups(:subgroup9).children_allowed?
  end

  test "#children_of_type? and #children_of_type filter direct children by type" do
    group = groups(:group_one)
    project_type = Namespaces::ProjectNamespace.sti_name

    assert group.children_of_type?(project_type)
    assert_not group.children_of_type?(Namespaces::UserNamespace.sti_name)
    assert_includes group.children_of_type(project_type), namespaces_project_namespaces(:project1_namespace)
    assert(group.children_of_type(project_type).all? { |child| child.parent_id == group.id })
  end

  test "#validate_parent_type requires a parent for project namespaces" do
    namespace = Namespaces::ProjectNamespace.new(name: "orphan", path: "orphan", owner: users(:john_doe))

    namespace.validate_parent_type

    assert_includes namespace.errors[:parent_id], "must be set for a project namespace"
  end

  test "#validate_parent_type rejects a project namespace parent" do
    group = Group.new(name: "child", path: "child", parent: namespaces_project_namespaces(:project1_namespace))

    group.validate_parent_type

    assert_includes group.errors[:parent_id], "project namespace cannot be the parent of another namespace"
  end

  test "#validate_parent_type rejects any parent for user namespaces" do
    namespace = Namespaces::UserNamespace.new(name: "user ns", path: "user-ns", parent: groups(:group_one))

    namespace.validate_parent_type

    assert_includes namespace.errors[:parent_id], "cannot be used for user namespace"
  end

  test "#validate_parent_type skips parent checks when the parent cannot be found" do
    namespace = Namespaces::ProjectNamespace.new(name: "dangling", path: "dangling", parent_id: SecureRandom.uuid)

    namespace.validate_parent_type

    assert_empty namespace.errors[:parent_id]
  end

  test "#update_metadata_summary_by_namespace_transfer moves counts from a group to a group" do
    transferred = namespaces_project_namespaces(:project1_namespace)
    old_group = groups(:group_one)
    new_group = groups(:group_two)

    old_count = old_group.metadata_summary["metadatafield1"]
    new_count = new_group.metadata_summary["metadatafield1"].to_i

    new_group.update_metadata_summary_by_namespace_transfer(transferred, old_group)

    assert_equal old_count - 10, old_group.reload.metadata_summary["metadatafield1"]
    assert_equal new_count + 10, new_group.reload.metadata_summary["metadatafield1"]
  end

  test "#update_metadata_summary_by_namespace_transfer skips user namespaces and a missing old namespace" do
    transferred = namespaces_project_namespaces(:project1_namespace)
    user_namespace = namespaces_user_namespaces(:john_doe_namespace)
    group = groups(:group_two)

    assert_no_changes -> { user_namespace.reload.metadata_summary } do
      user_namespace.update_metadata_summary_by_namespace_transfer(transferred, nil)
    end

    new_count = group.metadata_summary["metadatafield1"].to_i
    assert_no_changes -> { user_namespace.reload.metadata_summary } do
      group.update_metadata_summary_by_namespace_transfer(transferred, user_namespace)
    end
    assert_equal new_count + 10, group.reload.metadata_summary["metadatafield1"]
  end

  test "#update_metadata_summary_by_namespace_transfer does nothing without metadata" do
    transferred = namespaces_project_namespaces(:project1_namespace)
    transferred.metadata_summary = {}
    old_group = groups(:group_one)
    new_group = groups(:group_two)

    assert_no_changes -> { [ old_group.reload.metadata_summary, new_group.reload.metadata_summary ] } do
      new_group.update_metadata_summary_by_namespace_transfer(transferred, old_group)
    end
  end

  test "#update_metadata_summary_by_namespace_deletion subtracts its counts from its ancestors" do
    namespace = namespaces_project_namespaces(:project1_namespace)
    parent = namespace.parent

    assert_difference -> { parent.reload.metadata_summary["metadatafield1"] }, -10 do
      namespace.update_metadata_summary_by_namespace_deletion
    end

    namespace.metadata_summary = {}
    assert_no_changes -> { parent.reload.metadata_summary } do
      namespace.update_metadata_summary_by_namespace_deletion
    end
  end

  test "#metadata_fields returns the sorted metadata summary keys" do
    namespace = namespaces_project_namespaces(:project1_namespace)
    namespace.metadata_summary = { "zeta" => 1, "alpha" => 2 }

    assert_equal %w[alpha zeta], namespace.metadata_fields
  end

  test "#propagate_samples_count_delta ignores a zero delta" do
    namespace = namespaces_project_namespaces(:project31_namespace)
    ancestors = Group.where(id: namespace.group_ancestor_ids)

    assert_no_changes -> { ancestors.order(:id).pluck(:samples_count) } do
      namespace.propagate_samples_count_delta(0)
    end
  end

  test ".transfer_samples_count_delta without an old parent only increments the new parent ancestors" do
    assert_difference -> { groups(:subgroup_twelve_b).reload.samples_count } => 2,
                      -> { groups(:group_twelve).reload.samples_count } => 2 do
      Namespace.transfer_samples_count_delta(nil, groups(:subgroup_twelve_b), 2)
    end
  end

  test "transferring a group to a new parent moves its samples count between ancestors" do
    group = groups(:subgroup_twelve_a_a)
    old_parent = groups(:subgroup_twelve_a)
    new_parent = groups(:group_two)

    assert_difference -> { old_parent.reload.samples_count } => -2,
                      -> { groups(:group_twelve).reload.samples_count } => -2,
                      -> { new_parent.reload.samples_count } => 2 do
      group.update!(parent: new_parent)
    end
  end

  test "creating a project namespace without a project skips samples count propagation" do
    Namespace.expects(:transfer_samples_count_delta).never

    Namespaces::ProjectNamespace.create!(name: "No Project", path: "no-project", owner: users(:john_doe),
                                         parent: groups(:group_one))
  end

  test "destroying and restoring a group without samples leaves ancestor counts unchanged" do
    parent = groups(:group_one)
    group = Group.create!(name: "Empty Child", path: "empty-child", parent:, owner: users(:john_doe))

    assert_no_changes -> { parent.reload.samples_count } do
      group.destroy
      Group.restore(group.id, recursive: true)
    end
  end

  test "restoring a group restores its route and restoring it again leaves the route intact" do
    group = groups(:group_one)

    group.destroy
    assert_nil Route.find_by(source_id: group.id)

    Group.restore(group.id)
    assert_equal "group-1", Route.find_by(source_id: group.id)&.path

    # The route is no longer deleted, so a second restore has no deleted route to restore.
    group.reload.restore
    assert_equal "group-1", Route.find_by(source_id: group.id)&.path
    assert_equal 1, Route.with_deleted.where(source_id: group.id).count
  end

  test "really destroying a namespace nullifies its workflow executions" do
    namespace = Group.create!(name: "Doomed", path: "doomed", owner: users(:john_doe))
    workflow_execution = workflow_executions(:irida_next_example_completed)
    workflow_execution.update_column(:namespace_id, namespace.id) # rubocop:disable Rails/SkipsModelValidations

    namespace.really_destroy!

    assert_nil workflow_execution.reload.namespace_id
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

  test "#without_descendants does not treat path-prefix siblings as descendants" do
    owner = users(:john_doe)
    base = Group.create!(name: "wd-prefix", path: "wd-prefix", owner:)
    base_child = Group.create!(name: "child", path: "child", parent: base, owner:)
    base_grandchild = Group.create!(name: "grandchild", path: "grandchild", parent: base_child, owner:)
    longer = Group.create!(name: "wd-prefix0", path: "wd-prefix0", owner:)
    suffixed = Group.create!(name: "wd-prefix-x", path: "wd-prefix-x", owner:)
    dotted = Group.create!(name: "wd-prefix.x", path: "wd-prefix.x", owner:)
    suffixed_child = Group.create!(name: "child", path: "child", parent: suffixed, owner:)
    all = [ base, base_child, base_grandchild, longer, suffixed, dotted, suffixed_child ]

    assert_equal [ base, longer, suffixed, dotted ].map(&:id).sort,
                 Group.where(id: all).without_descendants.pluck(:id).sort
    assert_equal [ base_child, longer, suffixed_child ].map(&:id).sort,
                 Group.where(id: [ base_child, base_grandchild, longer, suffixed_child ]).without_descendants.pluck(:id).sort

    inputs = [
      Group.where(id: all),
      Group.where(id: [ base_child, base_grandchild, longer, suffixed_child ]),
      Group.where(id: [ base_grandchild, dotted ]),
      Group.all,
      Namespace.all
    ]
    inputs.each do |input|
      assert_equal expected_without_descendant_ids(input), input.without_descendants.pluck(:id).sort
    end
  end

  test "#without_descendants treats underscores in paths literally, not as LIKE wildcards" do
    owner = users(:john_doe)
    target = Group.create!(name: "wd_us", path: "wd_us", owner:)
    target_child = Group.create!(name: "kid", path: "kid", parent: target, owner:)
    target_grandchild = Group.create!(name: "g_c", path: "g_c", parent: target_child, owner:)
    look_alike = Group.create!(name: "wdXus", path: "wdXus", owner:)
    look_alike_child = Group.create!(name: "kid", path: "kid", parent: look_alike, owner:)
    dashed = Group.create!(name: "wd-us", path: "wd-us", owner:)
    dashed_child = Group.create!(name: "kid", path: "kid", parent: dashed, owner:)
    nested_root = Group.create!(name: "wd-nested", path: "wd-nested", owner:)
    nested_target = Group.create!(name: "a_b", path: "a_b", parent: nested_root, owner:)
    nested_look_alike = Group.create!(name: "aXb", path: "aXb", parent: nested_root, owner:)
    nested_look_alike_child = Group.create!(name: "kid", path: "kid", parent: nested_look_alike, owner:)
    all = [ target, target_child, target_grandchild, look_alike, look_alike_child, dashed, dashed_child,
            nested_root, nested_target, nested_look_alike, nested_look_alike_child ]

    # Children of look-alike paths are not descendants of the underscore path, so they are kept.
    assert_equal [ target, look_alike_child, dashed_child ].map(&:id).sort,
                 Group.where(id: [ target, look_alike_child, dashed_child ]).without_descendants.pluck(:id).sort
    assert_equal [ nested_target, nested_look_alike_child ].map(&:id).sort,
                 Group.where(id: [ nested_target, nested_look_alike_child ]).without_descendants.pluck(:id).sort

    # Real descendants of underscore paths are still excluded.
    assert_equal [ target.id ], Group.where(id: [ target, target_child, target_grandchild ]).without_descendants.pluck(:id)
    assert_equal [ target_child.id ], Group.where(id: [ target_child, target_grandchild ]).without_descendants.pluck(:id)
    assert_equal [ target, look_alike, dashed, nested_root ].map(&:id).sort,
                 Group.where(id: all).without_descendants.pluck(:id).sort

    [
      Group.where(id: all),
      Group.where(id: [ target, look_alike_child, dashed_child, nested_target, nested_look_alike_child ]),
      Group.where(id: [ target_grandchild, look_alike, nested_look_alike ])
    ].each do |input|
      assert_equal expected_without_descendant_ids(input), input.without_descendants.pluck(:id).sort
    end
  end

  test "#without_descendants with soft-deleted namespaces in the relation" do
    owner = users(:john_doe)
    parent = Group.create!(name: "wd-deleted", path: "wd-deleted", owner:)
    child = Group.create!(name: "child", path: "child", parent:, owner:)
    grandchild = Group.create!(name: "grandchild", path: "grandchild", parent: child, owner:)
    live_parent = Group.create!(name: "wd-live", path: "wd-live", owner:)
    live_child = Group.create!(name: "child", path: "child", parent: live_parent, owner:)

    parent.destroy!
    assert_predicate Route.with_deleted.find_by(source: parent), :deleted?

    # Soft-deleted namespaces (and their soft-deleted routes) never act as ancestors or appear in the result.
    with_deleted = Group.with_deleted.where(id: [ parent, child, grandchild, live_parent, live_child ])
    assert_equal [ live_parent.id ], with_deleted.without_descendants.pluck(:id)
    assert_equal expected_without_descendant_ids(with_deleted), with_deleted.without_descendants.pluck(:id).sort

    # A soft-deleted namespace whose route is still live is still matched by path.
    live_parent.update_column(:deleted_at, Time.current) # rubocop:disable Rails/SkipsModelValidations
    relation = Group.with_deleted.where(id: [ live_parent, live_child ])
    assert_equal expected_without_descendant_ids(relation), relation.without_descendants.pluck(:id).sort
    assert_equal [ live_parent.id ], relation.without_descendants.pluck(:id)
    assert_equal [ live_child.id ], Group.where(id: [ live_parent, live_child ]).without_descendants.pluck(:id)
  end

  test "#without_descendants composes with ransack, ordering, limit, count and include_route" do
    owner = users(:john_doe)
    parent = Group.create!(name: "WD Compose Parent", path: "wd-compose", owner:, created_at: 3.days.ago)
    child = Group.create!(name: "WD Compose Child", path: "child", parent:, owner:, created_at: 2.days.ago)
    other = Group.create!(name: "WD Compose Other", path: "wd-compose-other", owner:, created_at: 1.day.ago)
    other_child = Group.create!(name: "WD Compose Other Child", path: "child", parent: other, owner:)

    base = Group.where(id: [ parent, child, other, other_child ])

    ransacked = base.ransack(name_cont: "Child").result.without_descendants
    assert_equal [ child, other_child ].map(&:id).sort, ransacked.pluck(:id).sort

    ransacked = base.ransack(name_cont: "WD Compose").result.without_descendants
    assert_equal [ parent, other ].map(&:id).sort, ransacked.pluck(:id).sort

    ordered = base.order(created_at: :desc).without_descendants
    assert_equal 2, ordered.count
    assert_equal [ other, parent ].map(&:id), ordered.reorder(created_at: :desc).pluck(:id)
    assert_equal [ parent.id ], ordered.reorder(created_at: :asc).limit(1).pluck(:id)
    assert_equal [ parent.id ], ordered.reorder(created_at: :desc).offset(1).limit(1).pluck(:id)

    result = base.without_descendants.ransack(s: "created_at desc").result.include_route
    assert_equal 2, result.count
    records = result.to_a
    assert_equal [ other, parent ].map(&:id), records.map(&:id)
    assert(records.all? { |record| record.association(:route).loaded? })
    assert_equal %w[wd-compose-other wd-compose], records.map(&:full_path)
  end

  test "#without_descendants composes with the public_groups authorized scope" do
    user = users(:john_doe)
    owner = users(:james_doe)
    public_root = Group.create!(name: "WD Public Root", path: "wd-public-root", owner:, public: true)
    public_child = Group.create!(name: "WD Public Child", path: "child", parent: public_root, owner:, public: true)
    public_nested = Group.create!(name: "WD Public Nested", path: "nested", parent: public_child, owner:, public: true)
    private_root = Group.create!(name: "WD Private Root", path: "wd-private-root", owner:)
    public_under_private = Group.create!(name: "WD Public Sub", path: "public-sub", parent: private_root, owner:)
    public_under_private_child = Group.create!(name: "WD Sub Child", path: "child", parent: public_under_private,
                                               owner:)
    # Legacy data: a public subgroup below a private parent, whose private child is public via its ancestor.
    public_under_private.update_column(:public, true) # rubocop:disable Rails/SkipsModelValidations

    policy = GroupPolicy.new(user:)
    public_scope = policy.apply_scope(Group, type: :relation, name: :public_groups)
    result = policy.apply_scope(Group, type: :relation, name: :public_groups).without_descendants

    expected = expected_without_descendant_ids(public_scope)
    assert_equal expected, result.pluck(:id).sort
    assert_equal expected.size, result.count
    assert_includes expected, public_root.id
    assert_includes expected, public_under_private.id
    assert_not_includes expected, public_child.id
    assert_not_includes expected, public_nested.id
    assert_not_includes expected, public_under_private_child.id
    assert_not_includes expected, private_root.id

    ransacked = public_scope.ransack(name_cont: "WD").result.without_descendants
    assert_equal [ public_root, public_under_private ].map(&:id).sort, ransacked.pluck(:id).sort
    assert_equal expected_without_descendant_ids(public_scope.ransack(name_cont: "WD").result),
                 ransacked.pluck(:id).sort

    paged = result.ransack(s: "created_at desc").result.include_route
    assert_equal expected.size, paged.count
    assert_equal expected.sort, paged.limit(expected.size).to_a.map(&:id).sort

    authorized = policy.apply_scope(Group, type: :relation)
    assert_equal expected_without_descendant_ids(authorized), authorized.without_descendants.pluck(:id).sort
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
    project_namespace.project.update_column(:samples_count, nil) # rubocop:disable Rails/SkipsModelValidations

    assert_nothing_raised do
      project_namespace.destroy
    end

    assert_nothing_raised do
      Namespace.restore(project_namespace.id, recursive: true)
    end
  end

  test "create_bot creates a new project bot account" do
    namespace = projects(:project1).namespace
    user = users(:john_doe)
    project_bot_type = User.user_types[:project_bot]
    valid_attributes = {
      user_attributes: {
        members_attributes: {
          '0': { access_level: Member::AccessLevel::UPLOADER }
        },
        personal_access_tokens_attributes: [
          { name: "Uploader", scopes: %w[read_api api] }
        ]
      }
    }

    assert_difference -> { User.count } => 1, -> { PersonalAccessToken.count } => 1, -> { Member.count } => 1 do
      bot_account = namespace.create_bot(bot_type: project_bot_type, attributes: valid_attributes, created_by: user)

      assert bot_account.persisted?
      assert_equal "project_bot", bot_account.user.user_type
    end
  end

  test "create_bot creates a new group bot account" do
    namespace = groups(:group_one)
    user = users(:john_doe)
    group_bot_type = User.user_types[:group_bot]
    valid_attributes = {
      user_attributes: {
        members_attributes: {
          '0': { access_level: Member::AccessLevel::UPLOADER }
        },
        personal_access_tokens_attributes: [
          { name: "Uploader", scopes: %w[read_api api] }
        ]
      }
    }

    assert_difference -> { User.count } => 1, -> { PersonalAccessToken.count } => 1, -> { Member.count } => 1 do
      bot_account = namespace.create_bot(bot_type: group_bot_type, attributes: valid_attributes, created_by: user)

      assert bot_account.persisted?
      assert_equal "group_bot", bot_account.user.user_type
    end
  end

  test "create_bot does not persist when token name is missing" do
    namespace = projects(:project1).namespace
    user = users(:john_doe)
    project_bot_type = User.user_types[:project_bot]
    invalid_attributes = {
      user_attributes: {
        members_attributes: {
          '0': { access_level: Member::AccessLevel::UPLOADER }
        },
        personal_access_tokens_attributes: [
          { scopes: %w[read_api api] }
        ]
      }
    }

    assert_no_difference [ "User.count", "PersonalAccessToken.count", "Member.count" ] do
      bot_account = namespace.create_bot(bot_type: project_bot_type, attributes: invalid_attributes, created_by: user)

      assert bot_account.user.personal_access_tokens[0].errors.added?(:name, :blank)
    end
  end

  test "create_bot does not persist when access level is missing" do
    namespace = projects(:project1).namespace
    user = users(:john_doe)
    project_bot_type = User.user_types[:project_bot]
    invalid_attributes = {
      user_attributes: {
        personal_access_tokens_attributes: [
          { name: "newtoken", scopes: %w[read_api api] }
        ]
      }
    }

    assert_no_difference [ "User.count", "PersonalAccessToken.count", "Member.count" ] do
      bot_account = namespace.create_bot(bot_type: project_bot_type, attributes: invalid_attributes, created_by: user)

      assert bot_account.user.members[0].errors.added?(:access_level, :blank)
    end
  end

  test "create_bot does not create personal access tokens for automation bots" do
    namespace = projects(:project1).namespace
    user = users(:john_doe)
    project_automation_bot_type = User.user_types[:project_automation_bot]
    valid_attributes = {
      user_attributes: {
        members_attributes: {
          '0': { access_level: Member::AccessLevel::UPLOADER }
        }
      }
    }

    assert_difference -> { User.count } => 1, -> { PersonalAccessToken.count } => 0, -> { Member.count } => 1 do
      namespace.create_bot(bot_type: project_automation_bot_type, attributes: valid_attributes, created_by: user)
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

  test "#self_and_ancestors_of_type on a soft-deleted namespace returns its live ancestors" do
    project_namespace = namespaces_project_namespaces(:project31_namespace)
    project_namespace.destroy!

    assert Route.only_deleted.exists?(source: project_namespace)
    assert_equal [ groups(:group_twelve), groups(:subgroup_twelve_a), groups(:subgroup_twelve_a_a) ].map(&:id).sort,
                 project_namespace.self_and_ancestors_of_type(
                   [ Namespaces::ProjectNamespace.sti_name, Group.sti_name ]
                 ).pluck(:id).sort
  end

  test "#self_and_ancestors_of_type uses the live route when the namespace also has a soft-deleted route" do
    owner = users(:john_doe)
    parent = Group.create!(name: "Live Parent", path: "live-parent", owner:)
    old_parent = Group.create!(name: "Old Parent", path: "old-parent", owner:)
    child = Group.create!(name: "Moved Child", path: "moved-child", parent:, owner:)
    Route.insert!({ source_id: child.id, source_type: Namespace.sti_name, path: "old-parent/moved-child",
                    name: "Old Parent / Moved Child", deleted_at: 1.day.ago })

    ancestor_ids = assert_nothing_raised { child.self_and_ancestors_of_type(Group.sti_name).pluck(:id) }

    assert_equal [ parent, child ].map(&:id).sort, ancestor_ids.sort
    assert_not_includes ancestor_ids, old_parent.id
  end

  test "#self_and_ancestors ignores groups whose path only shares a prefix" do
    owner = users(:john_doe)
    abc = Group.create!(name: "Prefix Abc", path: "prefix-abc", owner:)
    abc_def = Group.create!(name: "Prefix Abc Def", path: "prefix-abc-def", owner:)
    abc_def_kid = Group.create!(name: "Kid", path: "kid", parent: abc_def, owner:)

    assert_equal [ abc_def, abc_def_kid ].map(&:id).sort,
                 Group.where(id: abc_def_kid.id).self_and_ancestors.pluck(:id).sort
    assert_not_includes Group.where(id: abc_def_kid.id).self_and_ancestor_ids.pluck(:id), abc.id
    assert_equal [ abc_def, abc_def_kid ].map(&:id).sort,
                 abc_def_kid.self_and_ancestors_of_type(Group.sti_name).pluck(:id).sort
  end

  test "#self_and_ancestors treats underscores in ancestor paths literally" do
    owner = users(:john_doe)
    underscore = Group.create!(name: "Ancestor Under Score", path: "ancestor_under", owner:)
    look_alike = Group.create!(name: "Ancestor Under X", path: "ancestorXunder", owner:)
    look_alike_kid = Group.create!(name: "Kid", path: "kid", parent: look_alike, owner:)

    assert_equal [ look_alike, look_alike_kid ].map(&:id).sort,
                 Group.where(id: look_alike_kid.id).self_and_ancestors.pluck(:id).sort
    assert_not_includes Group.where(id: look_alike_kid.id).self_and_ancestor_ids.pluck(:id), underscore.id
    assert_equal [ look_alike, look_alike_kid ].map(&:id).sort,
                 look_alike_kid.self_and_ancestors_of_type(Group.sti_name).pluck(:id).sort
  end

  test "self_and_ancestor_paths_of matches exactly a path's live self-and-ancestor paths" do
    # Every candidate a whole-segment or string-prefix mistake could produce, each as a live route and
    # as a soft-deleted one that must never match.
    candidates = [ "a/b/c", "a/b", "a", "", "a/", "a/b/", "/a", "b", "c", "b/c", "a/b/c/d", "a/b/c/", "ab", "a/bc" ]
    rows = candidates.flat_map { |path| [ "(#{Namespace.connection.quote(path)}, NULL::timestamp)",
                                          "(#{Namespace.connection.quote(path)}, now())" ] }
    routes = Arel::Table.new(:routes)
    matching_paths = lambda do |input|
      condition = Namespace.self_and_ancestor_paths_of(routes, Arel::Nodes::Quoted.new(input))
      Namespace.connection.select_values(
        "SELECT routes.path FROM (VALUES #{rows.join(', ')}) AS routes(path, deleted_at) WHERE #{condition.to_sql}"
      ).sort
    end

    assert_equal Route.new(path: "a/b/c").split_path_parts.sort, matching_paths.call("a/b/c")
    assert_equal Route.new(path: "a").split_path_parts, matching_paths.call("a")
    assert_empty matching_paths.call(nil)
    assert_empty matching_paths.call("")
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

  # Ruby reference: keep namespaces (with live routes) that have no ancestor path within the relation.
  def expected_without_descendant_ids(relation)
    rows = relation.unscope(:order, :limit, :offset).joins(:route).pluck(:id, Route.arel_table[:path])
    paths = rows.map(&:last)
    rows.reject { |_, path| paths.any? { |other| path.start_with?("#{other}/") } }.map(&:first).uniq.sort
  end
end

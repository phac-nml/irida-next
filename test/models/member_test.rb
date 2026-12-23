# frozen_string_literal: true

require "test_helper"

# Records are built in-test so fixture memberships and group links don't interfere.
class MemberTest < ActiveSupport::TestCase
  AccessLevel = Member::AccessLevel

  def setup
    @owner = users(:john_doe)
    @user = create_user("effective-access-user")
    @global_groups_was_enabled = Flipper.enabled?(:global_groups)
    Flipper.disable(:global_groups)
  end

  def teardown
    @global_groups_was_enabled ? Flipper.enable(:global_groups) : Flipper.disable(:global_groups)
  end

  test "effective_access_level ignores expired direct memberships" do
    expired = create_group("Expired Membership Group")
    active = create_group("Active Membership Group")
    add_member(@user, expired, AccessLevel::MAINTAINER, expires_at: 2.days.ago)
    add_member(@user, active, AccessLevel::ANALYST, expires_at: 2.days.from_now)

    assert_equal AccessLevel::NO_ACCESS, Member.effective_access_level(expired, @user)
    assert_equal AccessLevel::ANALYST, Member.effective_access_level(active, @user)
  end

  test "effective_access_level inherits memberships from ancestor groups" do
    parent = create_group("Inherited Parent Group")
    child = create_group("Inherited Child Group", parent:)
    grandchild = create_group("Inherited Grandchild Group", parent: child)
    add_member(@user, parent, AccessLevel::ANALYST)

    assert_equal AccessLevel::ANALYST, Member.effective_access_level(parent, @user)
    assert_equal AccessLevel::ANALYST, Member.effective_access_level(child, @user)
    assert_equal AccessLevel::ANALYST, Member.effective_access_level(grandchild, @user)
  end

  test "effective_access_level uses a direct membership higher than an inherited one" do
    parent = create_group("Direct Wins Parent Group")
    child = create_group("Direct Wins Child Group", parent:)
    add_member(@user, parent, AccessLevel::GUEST)
    add_member(@user, child, AccessLevel::OWNER)

    assert_equal AccessLevel::GUEST, Member.effective_access_level(parent, @user)
    assert_equal AccessLevel::OWNER, Member.effective_access_level(child, @user)
  end

  test "effective_access_level caps group link access at the user's level in the linked group" do
    shared_with = create_group("Shared With Group")
    capped_by_member = create_group("Capped By Member Group")
    capped_by_link = create_group("Capped By Link Group")
    add_member(@user, shared_with, AccessLevel::ANALYST)
    create_link(shared_with, capped_by_member, AccessLevel::OWNER)
    create_link(shared_with, capped_by_link, AccessLevel::GUEST)

    assert_equal AccessLevel::ANALYST, Member.effective_access_level(capped_by_member, @user)
    assert_equal AccessLevel::GUEST, Member.effective_access_level(capped_by_link, @user)
  end

  test "effective_access_level applies a group link on an ancestor to descendants" do
    shared_with = create_group("Ancestor Link Source Group")
    target = create_group("Ancestor Link Target Group")
    target_child = create_group("Ancestor Link Target Child Group", parent: target)
    add_member(@user, shared_with, AccessLevel::MAINTAINER)
    create_link(shared_with, target, AccessLevel::ANALYST)

    assert_equal AccessLevel::ANALYST, Member.effective_access_level(target_child, @user)
  end

  test "effective_access_level ignores expired group links" do
    shared_with = create_group("Expired Link Source Group")
    target = create_group("Expired Link Target Group")
    add_member(@user, shared_with, AccessLevel::MAINTAINER)
    create_link(shared_with, target, AccessLevel::MAINTAINER, expires_at: 2.days.ago)

    assert_equal AccessLevel::NO_ACCESS, Member.effective_access_level(target, @user)
  end

  test "effective_access_level ignores group links through an expired membership in the linked group" do
    shared_with = create_group("Expired Source Membership Group")
    target = create_group("Expired Source Membership Target Group")
    add_member(@user, shared_with, AccessLevel::MAINTAINER, expires_at: 2.days.ago)
    create_link(shared_with, target, AccessLevel::MAINTAINER)

    assert_equal AccessLevel::NO_ACCESS, Member.effective_access_level(target, @user)
  end

  test "effective_access_level does not chain group links through a linked group the user's membership has expired in" do
    member_group = create_group("Chain Member Group")
    middle_group = create_group("Chain Middle Group")
    target = create_group("Chain Target Group")
    add_member(@user, member_group, AccessLevel::OWNER)
    add_member(@user, middle_group, AccessLevel::OWNER, expires_at: 2.days.ago)
    create_link(member_group, middle_group, AccessLevel::MAINTAINER)
    create_link(middle_group, target, AccessLevel::MAINTAINER)

    assert_equal AccessLevel::MAINTAINER, Member.effective_access_level(middle_group, @user)
    assert_equal AccessLevel::NO_ACCESS, Member.effective_access_level(target, @user)
  end

  test "effective_access_level does not pass a linked group's public access on through its links" do
    public_source = create_group("Public Link Source Group", public: true)
    target = create_group("Public Link Target Group")
    add_member(@user, public_source, AccessLevel::MAINTAINER, expires_at: 2.days.ago)
    create_link(public_source, target, AccessLevel::MAINTAINER)
    Flipper.enable(:global_groups)

    assert_equal AccessLevel::GUEST, Member.effective_access_level(public_source, @user)
    assert_equal AccessLevel::NO_ACCESS, Member.effective_access_level(target, @user)
  end

  test "effective_access_level uses the highest competing group link" do
    low_source = create_group("Low Link Source Group")
    high_source = create_group("High Link Source Group")
    target = create_group("Competing Links Target Group")
    target_child = create_group("Competing Links Target Child Group", parent: target)
    add_member(@user, low_source, AccessLevel::OWNER)
    add_member(@user, high_source, AccessLevel::OWNER)
    create_link(low_source, target, AccessLevel::GUEST)
    create_link(high_source, target_child, AccessLevel::MAINTAINER)

    assert_equal AccessLevel::GUEST, Member.effective_access_level(target, @user)
    assert_equal AccessLevel::MAINTAINER, Member.effective_access_level(target_child, @user)
  end

  test "effective_access_level uses the best of tied group links whichever link was created first" do
    guest_source = create_group("Tie Link Guest Source Group")
    maintainer_source = create_group("Tie Link Maintainer Source Group")
    guest_first_target = create_group("Tie Link Guest First Target Group")
    maintainer_first_target = create_group("Tie Link Maintainer First Target Group")
    add_member(@user, guest_source, AccessLevel::GUEST)
    add_member(@user, maintainer_source, AccessLevel::MAINTAINER)
    create_link(guest_source, guest_first_target, AccessLevel::MAINTAINER)
    create_link(maintainer_source, guest_first_target, AccessLevel::MAINTAINER)
    create_link(maintainer_source, maintainer_first_target, AccessLevel::MAINTAINER)
    create_link(guest_source, maintainer_first_target, AccessLevel::MAINTAINER)

    assert_equal AccessLevel::MAINTAINER, Member.effective_access_level(guest_first_target, @user)
    assert_equal AccessLevel::MAINTAINER, Member.effective_access_level(maintainer_first_target, @user)
  end

  test "effective_access_level uses the best capped link rather than the highest link level" do
    owner_link_source = create_group("Owner Link Source Group")
    maintainer_link_source = create_group("Maintainer Link Source Group")
    target = create_group("Best Capped Link Target Group")
    add_member(@user, owner_link_source, AccessLevel::GUEST)
    add_member(@user, maintainer_link_source, AccessLevel::OWNER)
    create_link(owner_link_source, target, AccessLevel::OWNER)
    create_link(maintainer_link_source, target, AccessLevel::MAINTAINER)

    assert_equal AccessLevel::MAINTAINER, Member.effective_access_level(target, @user)
  end

  test "effective_access_level prefers direct membership over group links" do
    shared_with = create_group("Membership Over Link Source Group")
    target = create_group("Membership Over Link Target Group")
    add_member(@user, shared_with, AccessLevel::OWNER)
    add_member(@user, target, AccessLevel::GUEST)
    create_link(shared_with, target, AccessLevel::MAINTAINER)

    assert_equal AccessLevel::GUEST, Member.effective_access_level(target, @user)
  end

  test "effective_access_level grants owner on projects in the user's personal namespace" do
    personal_namespace = namespaces_user_namespaces(:john_doe_namespace)
    personal_project = namespaces_project_namespaces(:john_doe_project2_namespace)

    assert_equal AccessLevel::OWNER, Member.effective_access_level(personal_project, @owner)
    assert_equal AccessLevel::NO_ACCESS, Member.effective_access_level(personal_project, @user)
    assert_equal AccessLevel::NO_ACCESS, Member.effective_access_level(personal_namespace, @owner)
  end

  test "effective_access_level returns no access for unrelated and nil users" do
    group = create_group("No Access Group")
    personal_project = namespaces_project_namespaces(:john_doe_project2_namespace)

    assert_equal AccessLevel::NO_ACCESS, Member.effective_access_level(group, @user)
    assert_equal AccessLevel::NO_ACCESS, Member.effective_access_level(personal_project, @user)
    assert_equal AccessLevel::NO_ACCESS, Member.effective_access_level(group, nil)
    assert_equal AccessLevel::NO_ACCESS, Member.effective_access_level(personal_project, nil)
  end

  test "effective_access_level grants guest on public groups only with global groups enabled" do
    public_group = create_group("Public Access Group", public: true)
    private_group = create_group("Private Access Group")

    assert_equal AccessLevel::NO_ACCESS, Member.effective_access_level(public_group, @user)

    Flipper.enable(:global_groups)

    assert_equal AccessLevel::GUEST, Member.effective_access_level(public_group, @user)
    assert_equal AccessLevel::GUEST, Member.effective_access_level(public_group, nil)
    assert_equal AccessLevel::NO_ACCESS, Member.effective_access_level(private_group, @user)
  end

  test "effective_access_level without group links returns no access instead of raising when there is no membership" do
    shared_with = create_group("Excluded Link Source Group")
    target = create_group("Excluded Link Target Group")
    public_group = create_group("Excluded Link Public Group", public: true)
    add_member(@user, shared_with, AccessLevel::MAINTAINER)
    create_link(shared_with, target, AccessLevel::MAINTAINER)

    assert_equal AccessLevel::NO_ACCESS, Member.effective_access_level(target, @user, false)

    Flipper.enable(:global_groups)

    assert_equal AccessLevel::GUEST, Member.effective_access_level(public_group, @user, false)
  end

  test "access_level_in_namespace_group_links returns no access without a user or link" do
    group = create_group("Unlinked Group")

    assert_equal AccessLevel::NO_ACCESS, Member.access_level_in_namespace_group_links(nil, group)
    assert_equal AccessLevel::NO_ACCESS, Member.access_level_in_namespace_group_links(@user, group)
  end

  test "access_level_in_namespace_group_links returns the capped link level" do
    shared_with = create_group("Direct Helper Source Group")
    target = create_group("Direct Helper Target Group")
    add_member(@user, shared_with, AccessLevel::ANALYST)
    create_link(shared_with, target, AccessLevel::MAINTAINER)

    assert_equal AccessLevel::ANALYST, Member.access_level_in_namespace_group_links(@user, target)
  end

  test "effective_access_level grants link access through a membership on an ancestor of the linked group" do
    parent = create_group("Linked Group Parent")
    linked = create_group("Linked Group Child", parent:)
    target = create_group("Ancestor Membership Target Group")
    add_member(@user, parent, AccessLevel::ANALYST)
    create_link(linked, target, AccessLevel::MAINTAINER)

    assert_equal AccessLevel::ANALYST, Member.effective_access_level(target, @user)
  end

  test "effective_access_level ignores link access through a membership only on a descendant of the linked group" do
    linked = create_group("Linked Group With Member Child")
    child = create_group("Member Only Child Group", parent: linked)
    target = create_group("Descendant Membership Target Group")
    add_member(@user, child, AccessLevel::OWNER)
    create_link(linked, target, AccessLevel::MAINTAINER)

    assert_equal AccessLevel::NO_ACCESS, Member.effective_access_level(target, @user)
  end

  test "effective_access_level ignores links from groups whose path only shares a prefix with a membership" do
    member_group = create_group("Shared Prefix")
    dash_sibling = create_group("Shared Prefix Sibling")
    letter_sibling = create_group("Shared Prefixd")
    target = create_group("Shared Prefix Target Group")
    add_member(@user, member_group, AccessLevel::OWNER)
    create_link(dash_sibling, target, AccessLevel::MAINTAINER)
    create_link(letter_sibling, target, AccessLevel::MAINTAINER)

    assert_equal AccessLevel::NO_ACCESS, Member.effective_access_level(target, @user)
  end

  test "effective_access_level caps link access by the active membership when an ancestor membership expired" do
    parent = create_group("Expired Parent Membership Group")
    linked = create_group("Active Child Membership Group", parent:)
    target = create_group("Expired Parent Membership Target Group")
    add_member(@user, linked, AccessLevel::GUEST)
    add_member(@user, parent, AccessLevel::OWNER, expires_at: 2.days.ago)
    create_link(linked, target, AccessLevel::MAINTAINER)

    assert_equal AccessLevel::GUEST, Member.effective_access_level(target, @user)
  end

  test "effective_access_level grants link access to a project namespace" do
    shared_with = create_group("Project Link Source Group")
    project_namespace = namespaces_project_namespaces(:project1_namespace)
    add_member(@user, shared_with, AccessLevel::ANALYST)
    create_link(shared_with, project_namespace, AccessLevel::MAINTAINER)

    assert_equal AccessLevel::ANALYST, Member.effective_access_level(project_namespace, @user)
  end

  test "effective_access_level grants link access to projects inside a linked group" do
    shared_with = create_group("Parent Group Link Source Group")
    add_member(@user, shared_with, AccessLevel::ANALYST)
    create_link(shared_with, groups(:group_one), AccessLevel::GUEST)

    assert_equal AccessLevel::GUEST,
                 Member.effective_access_level(namespaces_project_namespaces(:project1_namespace), @user)
  end

  test "effective_access_level ignores soft-deleted links" do
    shared_with = create_group("Deleted Link Source Group")
    target = create_group("Deleted Link Target Group")
    add_member(@user, shared_with, AccessLevel::MAINTAINER)
    create_link(shared_with, target, AccessLevel::MAINTAINER).destroy!

    assert_equal AccessLevel::NO_ACCESS, Member.effective_access_level(target, @user)
  end

  test "effective_access_level ignores links from soft-deleted groups" do
    shared_with = create_group("Deleted Source Group")
    target = create_group("Deleted Source Target Group")
    add_member(@user, shared_with, AccessLevel::MAINTAINER)
    create_link(shared_with, target, AccessLevel::MAINTAINER)
    shared_with.destroy!

    assert_equal AccessLevel::NO_ACCESS, Member.effective_access_level(target.reload, @user)
  end

  test "effective_access_levels matches per-record levels for fixture namespaces reached through group links" do
    namespaces = Namespace.include_route.where(id: NamespaceGroupLink.select(:namespace_id)).to_a
    users = User.where(id: Member.where(namespace_id: NamespaceGroupLink.select(:group_id)).select(:user_id)).to_a
    link_only_levels = 0

    users.each do |user|
      expected = per_record_levels(namespaces, user)
      assert_equal expected, Member.effective_access_levels(namespaces, user), "access levels differ for #{user.email}"

      link_only_levels += namespaces.count do |namespace|
        expected[namespace.id].positive? && Member.for_namespace_and_ancestors(namespace).where(user:).none?
      end
    end

    assert_predicate link_only_levels, :positive?, "fixtures should reach some namespaces only through group links"
  end

  test "effective_access_levels matches per-record levels across link and membership edge cases" do
    namespaces = []

    # Competing links capped by the user's level in each linked group.
    high = create_group("Batch High Link Group")
    low = create_group("Batch Low Link Group")
    add_member(@user, high, AccessLevel::GUEST)
    add_member(@user, low, AccessLevel::ANALYST)
    namespaces << create_group("Batch Competing Target").tap do |target|
      create_link(high, target, AccessLevel::MAINTAINER)
      create_link(low, target, AccessLevel::MAINTAINER)
    end

    # A link on an ancestor reaches a subgroup and a project inside it, through a membership on the
    # linked group's parent.
    member_parent = create_group("Batch Member Parent")
    add_member(@user, member_parent, AccessLevel::MAINTAINER)
    shared_parent = create_group("Batch Shared Parent")
    create_link(create_group("Batch Linked Child", parent: member_parent), shared_parent, AccessLevel::ANALYST)
    subgroup = create_group("Batch Shared Subgroup", parent: shared_parent)
    namespaces << subgroup
    namespaces << Project.create!(creator: @owner,
                                  namespace_attributes: { name: "Batch Shared Project", path: "batch-shared-project",
                                                          parent: subgroup, owner: @owner }).namespace

    # Sharing is not passed on: a chain of links, an expired membership in the linked group, and a public
    # linked group the user isn't a member of all grant nothing.
    chain_root = create_group("Batch Chain Root")
    chain_middle = create_group("Batch Chain Middle")
    add_member(@user, chain_root, AccessLevel::MAINTAINER)
    create_link(chain_root, chain_middle, AccessLevel::MAINTAINER)
    namespaces << create_group("Batch Chain Target").tap do |target|
      create_link(chain_middle, target, AccessLevel::MAINTAINER)
    end
    expired = create_group("Batch Expired Membership Group")
    add_member(@user, expired, AccessLevel::MAINTAINER, expires_at: 2.days.ago)
    namespaces << create_group("Batch Expired Target").tap do |target|
      create_link(expired, target, AccessLevel::MAINTAINER)
    end
    namespaces << create_group("Batch Public Linked Target").tap do |target|
      create_link(create_group("Batch Public Linked Group", public: true), target, AccessLevel::MAINTAINER)
    end
    namespaces << create_group("Batch Public Target", public: true)

    namespaces = Namespace.include_route.where(id: namespaces).to_a
    [ false, true ].each do |global_groups|
      global_groups ? Flipper.enable(:global_groups) : Flipper.disable(:global_groups)
      [ @user, nil ].each do |user|
        expected = per_record_levels(namespaces, user)
        message = "global_groups=#{global_groups} user=#{user&.email.inspect}"
        assert_equal expected, Member.effective_access_levels(namespaces, user), message
        namespaces.each do |namespace|
          assert_equal expected.slice(namespace.id), Member.effective_access_levels([ namespace ], user), message
        end
      end
    end

    Flipper.disable(:global_groups)
    assert_equal [ AccessLevel::ANALYST, AccessLevel::ANALYST, AccessLevel::ANALYST ] + [ AccessLevel::NO_ACCESS ] * 4,
                 Member.effective_access_levels(namespaces, @user).values_at(*namespaces.map(&:id))
  end

  test "effective_access_levels query count does not grow with the number of group links" do
    build_targets = lambda do |count|
      Array.new(count) do |index|
        linked = create_group("Count #{count} Linked #{index}")
        add_member(@user, linked, AccessLevel::ANALYST)
        create_group("Count #{count} Target #{index}").tap do |target|
          create_link(linked, target, AccessLevel::MAINTAINER)
        end
      end
    end

    one_link = Group.include_route.where(id: build_targets.call(1)).to_a
    many_links = Group.include_route.where(id: build_targets.call(4)).to_a

    assert_equal [ AccessLevel::ANALYST ] * 4, Member.effective_access_levels(many_links, @user).values
    assert_equal count_queries { Member.effective_access_levels(one_link, @user) },
                 count_queries { Member.effective_access_levels(many_links, @user) }
  end

  private

  def create_user(name)
    User.create!(email: "#{name}@localhost", password: "password1", password_confirmation: "password1",
                 first_name: "Effective", last_name: "Access")
  end

  def create_group(name, parent: nil, public: false)
    Group.create!(name:, path: name.parameterize, parent:, owner: @owner, public:)
  end

  # Validation is skipped only for already-expired memberships, which can't be created through validation.
  def add_member(user, namespace, access_level, expires_at: nil)
    Member.new(user:, namespace:, access_level:, expires_at:, created_by: @owner)
          .tap { |m| m.save!(validate: expires_at.nil? || expires_at.future?) }
  end

  def create_link(group, namespace, group_access_level, expires_at: nil)
    NamespaceGroupLink.new(group:, namespace:, group_access_level:, expires_at:, namespace_type: namespace.type)
                      .tap { |link| link.save!(validate: false) }
  end

  def per_record_levels(namespaces, user)
    namespaces.to_h { |namespace| [ namespace.id, Member.effective_access_level(namespace, user) ] }
  end

  def count_queries(&)
    count = 0
    counter = lambda do |*, payload|
      count += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name])
    end
    ActiveRecord::Base.uncached { ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &) }
    count
  end
end

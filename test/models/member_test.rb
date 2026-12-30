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

  test "access_levels offers owner options to owners, maintainer options to maintainers and none to others" do
    group = create_group("Access Levels Group")
    owner = add_member(@user, group, AccessLevel::OWNER)
    maintainer = add_member(create_user("access-levels-maintainer"), group, AccessLevel::MAINTAINER)
    analyst = add_member(create_user("access-levels-analyst"), group, AccessLevel::ANALYST)

    assert_equal AccessLevel.access_level_options_owner, Member.access_levels(owner)
    assert_equal AccessLevel.access_level_options, Member.access_levels(maintainer)
    assert_empty Member.access_levels(analyst)
  end

  test "manager_emails returns manageable members in the locale, optionally excluding a member" do
    group = create_group("Manager Emails Group")
    owner = add_member(@user, group, AccessLevel::OWNER)
    maintainer = add_member(create_user("manager-emails-maintainer"), group, AccessLevel::MAINTAINER)
    add_member(create_user("manager-emails-analyst"), group, AccessLevel::ANALYST)
    add_member(create_user("manager-emails-french", locale: "fr"), group, AccessLevel::OWNER)

    assert_equal [ @user.email, maintainer.user.email ].sort, Member.manager_emails(group, "en")
    assert_equal [ maintainer.user.email ], Member.manager_emails(group, "en", AccessLevel.manageable, owner)
    assert_equal [ @user.email ], Member.manager_emails(group, :en, AccessLevel::OWNER)
    assert_equal [ "manager-emails-french@localhost" ], Member.manager_emails(group, "fr")
  end

  test "manager_emails includes the personal namespace owner only when their locale matches" do
    personal_project = namespaces_project_namespaces(:john_doe_project2_namespace)

    assert_includes Member.manager_emails(personal_project, "en"), @owner.email
    assert_not_includes Member.manager_emails(personal_project, "fr"), @owner.email
  end

  test "manager_emails of a personal project skips the owner once the owner is soft deleted" do
    @owner.destroy!
    personal_project = Namespace.with_deleted.find(namespaces_project_namespaces(:john_doe_project2_namespace).id)

    assert_nil personal_project.parent
    assert_not_includes Member.manager_emails(personal_project, "en"), @owner.email
  end

  test "with_access_level filters by access level and requires one" do
    group = create_group("With Access Level Group")
    owner = add_member(@user, group, AccessLevel::OWNER)
    guest = add_member(create_user("with-access-level-guest"), group, AccessLevel::GUEST)

    assert_equal [ owner ], Member.where(namespace: group).with_access_level(AccessLevel::OWNER).to_a
    assert_equal [ owner, guest ].sort_by(&:id),
                 Member.where(namespace: group).with_access_level([ AccessLevel::OWNER, AccessLevel::GUEST ]).sort_by(&:id)
    assert_raises(ArgumentError) { Member.with_access_level(nil) }
  end

  test "accessible access levels are exactly the levels a membership can be saved with" do
    group = create_group("Accessible Levels Group")
    user = create_user("accessible-levels")
    member_with = ->(access_level) { Member.new(user:, namespace: group, access_level:, created_by: @owner) }

    AccessLevel.accessible.each do |level|
      assert_predicate member_with.call(level), :valid?, "expected access level #{level} to be assignable"
    end
    no_access = member_with.call(AccessLevel::NO_ACCESS)
    assert_not no_access.valid?
    assert_predicate no_access.errors[:access_level], :present?
  end

  test "without_automation_bots excludes project automation bot memberships" do
    project_namespace = namespaces_project_namespaces(:project1_namespace)
    bot = users(:project1_automation_bot)

    assert Member.where(namespace: project_namespace, user: bot).exists?
    assert_not Member.where(namespace: project_namespace).without_automation_bots.exists?(user: bot)
    assert Member.where(namespace: project_namespace).without_automation_bots.exists?
  end

  test "ransack filters and sorts by allow-listed attributes and associations" do
    group = create_group("Ransack Member Group")
    other_group = create_group("Ransack Other Member Group")
    guest_user = create_user("ransack-guest")
    owner = add_member(@user, group, AccessLevel::OWNER)
    guest = add_member(guest_user, group, AccessLevel::GUEST)
    add_member(guest_user, other_group, AccessLevel::GUEST)

    in_group = Member.where(namespace: group)

    assert_equal [ owner, guest ], in_group.ransack(s: "access_level desc").result.to_a
    assert_equal [ guest ], in_group.ransack(user_email_cont: "ransack-guest").result.to_a
    assert_equal [ guest ], Member.ransack(user_email_cont: "ransack-guest", group_name_eq: group.name).result.to_a
    assert_equal [ owner, guest ].sort_by(&:id),
                 Member.ransack(namespace_name_eq: group.name).result.sort_by(&:id)
    assert_equal 2, in_group.ransack(created_by_email_cont: "nobody").result.count,
                 "conditions on non allow-listed associations are ignored"
  end

  test "destroying a non-owner member is allowed" do
    group = create_group("Non Owner Destroy Group")
    add_member(@user, group, AccessLevel::OWNER)
    maintainer = add_member(create_user("non-owner-destroy"), group, AccessLevel::MAINTAINER)

    assert maintainer.destroy
    assert maintainer.deleted?
  end

  test "destroying the sole owner of a subgroup is allowed when an ancestor group has an owner" do
    parent = create_group("Owned Parent Group")
    child = create_group("Sole Owner Child Group", parent:)
    add_member(@owner, parent, AccessLevel::OWNER)
    child_owner = add_member(@user, child, AccessLevel::OWNER)

    assert child_owner.destroy
    assert child_owner.deleted?
  end

  test "destroying the sole owner of a group is prevented" do
    group = create_group("Sole Owner Group")
    owner = add_member(@user, group, AccessLevel::OWNER)

    assert_not owner.destroy
    assert_not owner.reload.deleted?
    assert_includes owner.errors[:base],
                    I18n.t("activerecord.errors.models.member.destroy.last_member",
                           namespace_type: Group.model_name.human)
  end

  test "destroying the sole owner of a deleted namespace is allowed" do
    group = create_group("Deleted Namespace Owner Group")
    owner = add_member(@user, group, AccessLevel::OWNER)
    Namespace.where(id: group.id).update_all(deleted_at: Time.current) # rubocop:disable Rails/SkipsModelValidations

    member = Member.find(owner.id)

    assert_nil member.namespace
    assert member.destroy
  end

  test "update_descendant_memberships raises lower descendant memberships to the group access level" do
    parent = create_group("Descendant Memberships Parent Group")
    raised_child = create_group("Raised Descendant Group", parent:)
    owner_child = create_group("Owner Descendant Group", parent:)
    raised = add_member(@user, raised_child, AccessLevel::GUEST)
    unchanged = add_member(@user, owner_child, AccessLevel::OWNER)
    parent_member = add_member(@user, parent, AccessLevel::GUEST)
    parent_member.update!(access_level: AccessLevel::MAINTAINER)

    parent_member.update_descendant_memberships

    assert_equal AccessLevel::MAINTAINER, raised.reload.access_level
    assert_equal AccessLevel::OWNER, unchanged.reload.access_level
  end

  test "update_descendant_memberships does nothing for project memberships" do
    project_member = members(:project1_member_project_automation_bot)

    assert_nil project_member.update_descendant_memberships
  end

  private

  def create_user(name, locale: "en")
    User.create!(email: "#{name}@localhost", password: "password1", password_confirmation: "password1",
                 first_name: "Effective", last_name: "Access", locale:)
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
end

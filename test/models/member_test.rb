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

  test "create_member with valid params for group" do
    user = users(:steve_doe)
    group = groups(:group_one)
    current_user = users(:john_doe)
    valid_params = { user:,
                     access_level: Member::AccessLevel::OWNER }

    assert_difference -> { Member.count } => 1 do
      member = Member.new(valid_params)
      member.namespace = group
      member.create_member(current_user, true)
    end

    assert_enqueued_emails 1
  end

  test "create_member with no email notification" do
    user = users(:steve_doe)
    group = groups(:group_one)
    current_user = users(:john_doe)
    valid_params = { user:,
                     access_level: Member::AccessLevel::OWNER }

    assert_difference -> { Member.count } => 1 do
      member = Member.new(valid_params)
      member.namespace = group
      member.create_member(current_user)
    end
    assert_no_enqueued_emails
  end

  test "create_member with valid params for project" do
    user = users(:steve_doe)
    project = projects(:john_doe_project2)
    current_user = users(:john_doe)
    valid_params = { user:,
                     access_level: Member::AccessLevel::OWNER }

    assert_difference -> { Member.count } => 1 do
      member = Member.new(valid_params)
      member.namespace = project.namespace
      member.create_member(current_user, true)
    end

    assert_enqueued_emails 1
  end

  test "create_member with invalid params for group" do
    group = groups(:group_one)
    current_user = users(:john_doe)
    invalid_params = { user: nil,
                       access_level: Member::AccessLevel::OWNER }

    assert_no_difference("Member.count") do
      member = Member.new(invalid_params)
      member.namespace = group
      member.create_member(current_user, true)
    end
    assert_no_enqueued_emails
  end

  test "create_member with invalid params for project" do
    project = projects(:john_doe_project2)
    current_user = users(:john_doe)
    invalid_params = { user: current_user,
                       access_level: nil }

    assert_no_difference("Member.count") do
      member = Member.new(invalid_params)
      member.namespace = project.namespace
      member.create_member(current_user, true)
    end
    assert_no_enqueued_emails
  end

  test "create_member when member of a parent group with the OWNER role" do
    user = users(:michelle_doe)
    new_user = users(:ryan_doe)
    valid_params = { user: new_user,
                     access_level: Member::AccessLevel::OWNER }
    group = groups(:subgroup_one_group_three)

    assert_difference -> { Member.count } => 1 do
      member = Member.new(valid_params)
      member.namespace = group
      member.create_member(user, true)
    end
    assert_no_enqueued_emails
  end

  test "create_member when member of a parent group with MAINTAINER role" do
    user = users(:micha_doe)
    new_user = users(:ryan_doe)
    valid_params = { user: new_user,
                     access_level: Member::AccessLevel::MAINTAINER }
    group = groups(:subgroup_one_group_three)

    assert_difference -> { Member.count } => 1 do
      member = Member.new(valid_params)
      member.namespace = group
      member.create_member(user, true)
    end
    assert_no_enqueued_emails
  end

  test "create_member when member of a parent group with MAINTAINER role and member has OWNER role" do
    user = users(:micha_doe)
    valid_params = { user: users(:ryan_doe),
                     access_level: Member::AccessLevel::OWNER }
    group = groups(:subgroup_one_group_three)

    assert_no_difference("Member.count") do
      member = Member.new(valid_params)
      member.namespace = group
      member.create_member(user, true)
    end
    assert_no_enqueued_emails
  end

  test "create_member for project when member of a parent group with MAINTAINER role and project member has OWNER role" do
    project = projects(:project1)
    project_namespace = project.namespace
    user = users(:joan_doe)

    valid_params = { user: users(:steve_doe),
                     access_level: Member::AccessLevel::OWNER }

    assert_no_difference("Member.count") do
      member = Member.new(valid_params)
      member.namespace = project_namespace
      member.create_member(user, true)
    end
    assert_no_enqueued_emails
  end

  test "create_member logged using logidze for group" do
    user = users(:steve_doe)
    group = groups(:group_one)
    current_user = users(:john_doe)
    valid_params = { user:,
                     access_level: Member::AccessLevel::OWNER }

    group_member = Member.new(valid_params)
    group_member.namespace = group
    group_member.create_member(current_user, true)

    group_member.create_logidze_snapshot!

    assert_equal 1, group_member.log_data.version
    assert_equal 1, group_member.log_data.size
    assert_equal user.id, group_member.at(version: 1).user_id
    assert_equal Member::AccessLevel::OWNER, group_member.at(version: 1).access_level
  end

  test "create_member logged using logidze for project" do
    user = users(:steve_doe)
    project = projects(:john_doe_project2)
    current_user = users(:john_doe)
    valid_params = { user:,
                     access_level: Member::AccessLevel::OWNER }

    project_member = Member.new(valid_params)
    project_member.namespace = project.namespace
    project_member.create_member(current_user, true)

    project_member.create_logidze_snapshot!

    assert_equal 1, project_member.log_data.version
    assert_equal 1, project_member.log_data.size
    assert_equal user.id, project_member.at(version: 1).user_id
    assert_equal Member::AccessLevel::OWNER, project_member.at(version: 1).access_level
  end

  private

  def create_user(name)
    User.create!(email: "#{name}@localhost", password: "password1", password_confirmation: "password1",
                 first_name: "Effective", last_name: "Access")
  end

  def create_group(name, parent: nil, public: false)
    Group.create!(name:, path: name.parameterize, parent:, owner: @owner, public:)
  end

  test "destroy_member removes group member with correct permissions" do
    group = groups(:group_one)
    group_member = members(:group_one_member_joan_doe)
    user = users(:john_doe)

    assert_difference -> { Member.count } => -1 do
      group_member.destroy_member(user)
    end

    assert_enqueued_emails 1
    assert_enqueued_email_with MemberMailer, :access_revoked_user_email, args: [ group_member, group ]
  end

  test "destroy_member allows user to remove themselves as a group member" do
    group = groups(:group_one)
    group_member = members(:group_one_member_joan_doe)
    user = users(:joan_doe)

    assert_difference -> { Member.count } => -1 do
      group_member.destroy_member(user)
    end

    assert_enqueued_emails 1
    assert_enqueued_email_with MemberMailer, :access_revoked_user_email, args: [ group_member, group ]
  end

  test "destroy_member with group member OWNER role when current user only has Maintainer role" do
    group = groups(:group_one)
    group_member = members(:group_one_member_james_doe)
    user = users(:joan_doe)

    assert_no_difference [ "Member.count" ] do
      group_member.destroy_member(user)
    end

    assert group_member.errors.full_messages.include?(I18n.t("services.members.destroy.role_not_allowed"))
    assert_no_enqueued_emails
  end

  test "destroy_member removes project member with correct permissions" do
    project = projects(:john_doe_project2)
    project_namespace = project.namespace
    project_member = members(:project_two_member_james_doe)
    user = users(:john_doe)

    assert_difference -> { Member.count } => -1 do
      project_member.destroy_member(user)
    end

    assert_enqueued_emails 1
    assert_enqueued_email_with MemberMailer, :access_revoked_user_email, args: [ project_member, project_namespace ]
  end

  test "destroy_member with project member OWNER role when current user only has Maintainer role" do
    project = projects(:project1)
    project_namespace = project.namespace
    project_member = members(:project_one_member_john_doe)
    user = users(:joan_doe)

    assert_no_difference [ "Member.count" ] do
      project_member.destroy_member(user)
    end

    assert project_member.errors.full_messages.include?(I18n.t("services.members.destroy.role_not_allowed"))
    assert_no_enqueued_emails
  end

  test "update_member group member with valid params" do
    group = groups(:group_one)
    group_member = members(:group_one_member_joan_doe)
    user = users(:john_doe)
    valid_params = { user: group_member.user, access_level: Member::AccessLevel::OWNER }

    assert_equal group_member.access_level, Member::AccessLevel::MAINTAINER

    assert_changes -> { group_member.access_level }, to: Member::AccessLevel::OWNER do
      group_member.update_member(group, user, valid_params)
    end
  end

  test "update_member group member with invalid params" do
    group = groups(:group_one)
    group_member = members(:group_one_member_joan_doe)
    user = users(:john_doe)
    invalid_params = { user: group_member.user, access_level: 1000 }

    assert_no_changes -> { group_member } do
      group_member.update_member(group, user, invalid_params)
    end

    assert group_member.errors[:access_level].include?(
      I18n.t("activerecord.errors.models.member.attributes.access_level.inclusion")
    )
  end

  test "update_member your own group membership" do
    group = groups(:group_one)
    group_member = members(:group_one_member_joan_doe)
    user = users(:joan_doe)
    valid_params = { user: group_member.user, access_level: Member::AccessLevel::OWNER }

    assert_no_changes -> { group_member } do
      group_member.update_member(group, user, valid_params)
    end

    assert group_member.errors.full_messages.include?(I18n.t("services.members.update.cannot_update_self",
                                                            namespace_type: group.class.model_name.human))
  end

  test "update_member group member expiration to nil" do
    group = groups(:group_one)
    group_member = members(:group_one_member_joan_doe)
    user = users(:john_doe)
    valid_params = { user: group_member.user, expires_at: nil }

    assert_changes -> { group_member.expires_at }, to: nil do
      group_member.update_member(group, user, valid_params)
    end
  end

  test "update_member group member to OWNER role when current user only has Maintainer role" do
    group = groups(:group_one)
    group_member = members(:group_one_member_ryan_doe)
    user = users(:joan_doe)
    valid_params = { user: group_member.user, access_level: Member::AccessLevel::OWNER }

    assert_no_changes -> { group_member } do
      group_member.update_member(group, user, valid_params)
    end

    assert group_member.errors.full_messages.include?(I18n.t("services.members.update.role_not_allowed"))
  end

  test "update_member project member with valid params" do
    project = projects(:john_doe_project2)
    project_namespace = project.namespace
    project_member = members(:project_two_member_joan_doe)
    user = users(:john_doe)
    valid_params = { user: project_member.user, access_level: Member::AccessLevel::OWNER }

    assert_equal project_member.access_level, Member::AccessLevel::MAINTAINER

    assert_changes -> { project_member.access_level }, to: Member::AccessLevel::OWNER do
      project_member.update_member(project_namespace, user, valid_params)
    end
  end

  test "update_member project member with invalid params" do
    project = projects(:john_doe_project2)
    project_namespace = project.namespace
    project_member = members(:project_two_member_joan_doe)
    user = users(:john_doe)
    invalid_params = { user: project_member.user, access_level: 1000 }

    assert_no_changes -> { project_member } do
      project_member.update_member(project_namespace, user, invalid_params)
    end

    assert project_member.errors[:access_level].include?(
      I18n.t("activerecord.errors.models.member.attributes.access_level.inclusion")
    )
  end

  test "update_member your own project membership" do
    project = projects(:john_doe_project2)
    project_namespace = project.namespace
    project_member = members(:project_two_member_joan_doe)
    user = users(:joan_doe)
    valid_params = { user: project_member.user, access_level: Member::AccessLevel::OWNER }

    assert_no_changes -> { project_member } do
      project_member.update_member(project_namespace, user, valid_params)
    end

    assert project_member.errors.full_messages.include?(
      I18n.t("services.members.update.cannot_update_self",
             namespace_type: project_namespace.class.model_name.human)
    )
  end

  test "update_member project member expiration to nil" do
    project = projects(:john_doe_project2)
    project_namespace = project.namespace
    project_member = members(:project_two_member_joan_doe)
    user = users(:john_doe)
    valid_params = { user: project_member.user, expires_at: nil }

    assert_changes -> { project_member.expires_at }, to: nil do
      project_member.update_member(project_namespace, user, valid_params)
    end
  end

  test "update_member project member to OWNER role when current user only has Maintainer role" do
    project = projects(:project1)
    project_namespace = project.namespace
    project_member = members(:project_one_member_ryan_doe)
    user = users(:joan_doe)
    valid_params = { user: project_member.user, access_level: Member::AccessLevel::OWNER }

    assert_no_changes -> { project_member } do
      project_member.update_member(project_namespace, user, valid_params)
    end

    assert project_member.errors.full_messages.include?(I18n.t("services.members.update.role_not_allowed"))
  end

  test "update_member access level of group member to a higher level than they have in a project" do
    group = groups(:group_six)
    group_member = members(:group_six_member_james_doe)
    project_member = members(:project_twenty_three_member_james_doe)
    user = users(:john_doe)
    valid_params = { user: group_member.user, access_level: Member::AccessLevel::MAINTAINER }

    assert_equal group_member.access_level, Member::AccessLevel::GUEST
    assert_equal project_member.access_level, Member::AccessLevel::GUEST

    assert_changes -> { group_member.access_level }, to: Member::AccessLevel::MAINTAINER do
      group_member.update_member(group, user, valid_params)
    end
    perform_enqueued_jobs

    # group member is also a member of a descendant of the group so their access level is updated
    # to the same access level for the project membership
    assert_equal Member::AccessLevel::MAINTAINER, Member.find_by(id: project_member.id).access_level
  end

  test "update_member group member update changes logged using logidze" do
    group = groups(:group_one)
    group_member = members(:group_one_member_joan_doe)
    user = users(:john_doe)

    group_member.create_logidze_snapshot!

    assert_equal 1, group_member.log_data.version
    assert_equal 1, group_member.log_data.size

    valid_params = { user: group_member.user, access_level: Member::AccessLevel::OWNER }

    assert_changes -> { group_member.access_level }, to: Member::AccessLevel::OWNER do
      group_member.update_member(group, user, valid_params)
    end

    group_member.create_logidze_snapshot!

    assert_equal 2, group_member.log_data.version
    assert_equal 2, group_member.log_data.size

    assert_equal Member::AccessLevel::MAINTAINER, group_member.at(version: 1).access_level

    assert_equal Member::AccessLevel::OWNER, group_member.at(version: 2).access_level
  end

  test "update_member project member update changes logged using logidze" do
    project = projects(:john_doe_project2)
    project_namespace = project.namespace
    project_member = members(:project_two_member_joan_doe)
    user = users(:john_doe)

    project_member.create_logidze_snapshot!

    assert_equal 1, project_member.log_data.version
    assert_equal 1, project_member.log_data.size

    valid_params = { user: project_member.user, access_level: Member::AccessLevel::OWNER }

    assert_changes -> { project_member.access_level }, to: Member::AccessLevel::OWNER do
      project_member.update_member(project_namespace, user, valid_params)
    end

    project_member.create_logidze_snapshot!

    assert_equal 2, project_member.log_data.version
    assert_equal 2, project_member.log_data.size

    assert_equal Member::AccessLevel::MAINTAINER, project_member.at(version: 1).access_level

    assert_equal Member::AccessLevel::OWNER, project_member.at(version: 2).access_level
  end

  test "update_member group member who had no expires_at with invalid expires_at input" do
    group = groups(:group_five)
    group_member = members(:group_five_member_michelle_doe)
    user = users(:john_doe)
    valid_params = { user: group_member.user, expires_at: "invalid_entry" }

    assert_nil group_member.expires_at

    group_member.update_member(group, user, valid_params)

    assert_nil group_member.expires_at

    assert group_member.errors[:expires_at].include?(
      I18n.t("common.date.errors.invalid_input")
    )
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

# frozen_string_literal: true

require "test_helper"

class GroupsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:john_doe)
    @group = groups(:group_one)
  end

  test "should redirect index to dashboard_groups_url" do
    sign_in users(:john_doe)

    get groups_url
    assert_response :redirect
    assert_redirected_to dashboard_groups_url
  end

  test "should get new" do
    sign_in users(:john_doe)

    get new_group_url
    assert_response :success
  end

  test "should create group" do
    sign_in users(:john_doe)

    assert_difference("Group.count") do
      post groups_url, params: { group: { name: "New Group", path: "new_group" } }
    end

    assert_redirected_to group_url(Group.last)
  end

  test "should not create group with invalid params" do
    sign_in users(:john_doe)

    assert_no_difference("Group.count") do
      post groups_path, params: { group: { name: "Ne", path: "new_group", description: "This is a new group" } }
    end

    assert_response :unprocessable_content
  end

  test "should create subgroup" do
    sign_in users(:john_doe)

    assert_difference("Group.count") do
      post groups_path,
           params: { group: { name: "New Group", path:
           "new_group", description: "This is a new group",
                              parent_id: @group.id } }
    end

    assert_redirected_to group_path(Group.last.full_path)
  end

  test "should not create subgroup if user has insufficient permissions" do
    sign_in users(:ryan_doe)

    post groups_path,
         params: { group: { name: "New Group", path:
             "new_group", description: "This is a new group",
                            parent_id: @group.id } }

    assert_response :unauthorized
  end

  test "should show group" do
    sign_in users(:john_doe)

    get group_url(@group)
    assert_response :success
  end

  test "group show header counts match the per-record counts" do
    sign_in users(:john_doe)
    group = Group.find(@group.id)
    expected_projects = group.project_namespaces.count
    expected_subgroups = group.children.count
    expected_samples = group.aggregated_samples_count
    assert expected_projects.positive?
    assert expected_subgroups.positive?

    get group_url(@group)

    assert_response :success
    assert_select '[aria-describedby*="statistic-label-ns-stat-group-projects-"]', text: expected_projects.to_s
    assert_select '[aria-describedby*="statistic-label-ns-stat-group-subgroups-"]', text: expected_subgroups.to_s
    assert_select '[aria-describedby*="statistic-label-ns-stat-group-samples-"]',
                  text: ActiveSupport::NumberHelper.number_to_delimited(expected_samples)
  end

  test "group show header counts are batched with the namespace rows" do
    sign_in users(:john_doe)
    get group_url(@group) # warm up

    # Per-record single-type child counts (`children.count`, `project_namespaces.count`) and per-record
    # aggregated sample sums (no LATERAL join) must not be issued for the header.
    per_record_child_count = Regexp.new('\\ASELECT COUNT\\(\\*\\) FROM "namespaces" WHERE ' \
                                        '(?=.*"namespaces"\\."parent_id" = \\$\\d)' \
                                        '(?=.*"namespaces"\\."type" = \\$\\d)(?!.*GROUP BY)')
    assert_no_queries_match(per_record_child_count) do
      assert_no_queries_match(/SUM\("projects"\."samples_count"\)(?!.*LATERAL)/) do
        get group_url(@group)
      end
    end
    assert_response :success
  end

  test "group show distinguishes empty search results from a group without children" do
    sign_in users(:john_doe)

    get group_url(@group, subgroups_and_projects_q: { name_or_puid_i_cont: "no-such-namespace-xyz" })
    assert_response :success
    assert_includes response.body, I18n.t("components.viral.pagy.empty_state.title")
    assert_not_includes response.body, I18n.t("groups.show.subgroups.no_subgroups.title")

    empty_group = Groups::CreateService.new(@user, { name: "Childless Subgroup", path: "childless-subgroup",
                                                     parent_id: @group.id }).execute
    assert empty_group.persisted?, empty_group.errors.full_messages.to_sentence

    get group_url(empty_group)
    assert_response :success
    assert_includes response.body, I18n.t("groups.show.subgroups.no_subgroups.title")
    assert_not_includes response.body, I18n.t("components.viral.pagy.empty_state.title")
  end

  test "accessing group show on invalid page causes pagy overflow redirect" do
    sign_in users(:john_doe)

    assert_pagy_range_error_redirects_to_first_page(group_path(@group), redirect_path: group_canonical_path(@group))
  end

  test "accessing group show with an invalid limit redirects to the first page with the default limit" do
    sign_in users(:john_doe)

    assert_pagy_limit_error_redirects_to_default_limit(group_path(@group), "50abc",
                                                       redirect_path: group_canonical_path(@group))
  end

  test "should not show the group if member is expired" do
    sign_in users(:john_doe)

    group_member = members(:group_one_member_john_doe)
    group_member.expires_at = 10.days.ago.to_date
    group_member.save(validate: false)
    group = groups(:group_one)
    get group_path(group)
    assert_response :unauthorized
  end

  test "should not show the group if member is expired in linked group" do
    sign_in users(:david_doe)

    group_member = members(:group_four_member_david_doe)
    group_member.expires_at = 10.days.ago.to_date
    group_member.save(validate: false)
    group = groups(:david_doe_group_four)
    get group_path(group)
    assert_response :unauthorized
  end

  test "should not show a group that doesn't exist" do
    sign_in users(:john_doe)

    get group_path("#{@group.full_path}/fakesubgroup")

    assert_response :not_found
  end

  test "should get edit" do
    sign_in users(:john_doe)

    get edit_group_url(@group)
    assert_response :success
  end

  test "should not get edit if user has insufficient permissions" do
    sign_in users(:david_doe)

    get edit_group_path(@group)

    assert_response :unauthorized
  end

  test "should update group" do
    sign_in users(:john_doe)

    patch group_url(@group), params: { group: { name: "Updated Group", path: "updated_group" }, format: :turbo_stream }
    assert_redirected_to edit_group_url(@group.reload)
  end

  test "should not update group with invalid params" do
    sign_in users(:john_doe)

    assert_no_changes -> { @group.name } do
      patch group_path(@group), params: { group: { name: "NG" }, format: :turbo_stream }
    end
    assert_response :unprocessable_content
  end

  test "should destroy group" do
    sign_in users(:john_doe)

    assert_difference("Group.count", -@group.self_and_descendant_ids.count) do
      delete group_url(@group)
    end

    assert_redirected_to dashboard_groups_url
  end

  test "should not destroy group if user does not have sufficient permissions" do
    sign_in users(:joan_doe)

    assert_no_difference("Group.count") do
      delete group_path(@group)
    end

    assert_response :unauthorized
  end

  test "should transfer group" do
    sign_in users(:john_doe)
    new_namespace = groups(:group_two)

    put group_transfer_path(@group),
        params: { groups_transfer_form: { new_parent_id: new_namespace.id } }, as: :turbo_stream

    assert_response :redirect
  end

  test "should not create a new transfer with wrong parameters" do
    sign_in users(:john_doe)

    put group_transfer_path(@group),
        params: { groups_transfer_form: { new_parent_id: "" } }, as: :turbo_stream

    assert_response :unprocessable_content
  end

  test "should not transfer a group without permission" do
    sign_in users(:joan_doe)
    new_namespace = groups(:group_two)

    put group_transfer_path(@group),
        params: { groups_transfer_form: { new_parent_id: new_namespace.id } }, as: :turbo_stream

    assert_response :unauthorized
  end

  test "accessing group activity on invalid page causes pagy overflow redirect" do
    sign_in users(:john_doe)

    assert_pagy_range_error_redirects_to_first_page(group_activity_path(@group))
  end

  test "accessing group activity with an invalid limit redirects to the first page with the default limit" do
    sign_in users(:john_doe)

    assert_pagy_limit_error_redirects_to_default_limit(group_activity_path(@group), "50abc")
  end
end

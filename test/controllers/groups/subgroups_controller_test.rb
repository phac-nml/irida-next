# frozen_string_literal: true

require "test_helper"

module Groups
  class SubgroupsControllerTest < ActionDispatch::IntegrationTest
    setup do
      sign_in users(:john_doe)
      @group = groups(:group_one)
    end
    test "should get fragment of namesapce tree" do
      get group_subgroups_url(@group), params: { parent_id: @group.id, format: :turbo_stream }
      assert_response :ok
    end

    test "expanding a subgroup of the route group renders its children" do
      subgroup = groups(:subgroup1)

      get group_subgroups_url(@group), params: { parent_id: subgroup.id, format: :turbo_stream }

      assert_response :ok
      assert_select "turbo-stream[action='replace'][target='group_#{subgroup.id}']"
      subgroup.children.each do |child|
        assert_select "div##{ActionView::RecordIdentifier.dom_id(child)}", count: 1
      end
    end

    test "expanding a namespace shared into the route group renders its children" do
      group = groups(:group_five)
      shared_group = groups(:subgroup1)
      assert_includes group.shared_namespaces, shared_group
      assert_not_includes group.self_and_descendants, shared_group

      get group_subgroups_url(group), params: { parent_id: shared_group.id, format: :turbo_stream }

      assert_response :ok
      assert_select "turbo-stream[action='replace'][target='group_#{shared_group.id}']"
    end

    test "expanding a group the user cannot read is unauthorized" do
      sign_in users(:ryan_doe)
      group = groups(:group_three)
      unreadable_group = groups(:group_five)

      get group_subgroups_url(group), params: { parent_id: unreadable_group.id, format: :turbo_stream }

      assert_response :unauthorized
      assert_select "turbo-stream[target='group_#{unreadable_group.id}']", count: 0
    end
  end
end

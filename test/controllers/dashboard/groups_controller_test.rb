# frozen_string_literal: true

require "test_helper"

module Dashboard
  class GroupsControllerTest < ActionDispatch::IntegrationTest
    def expand_params(group)
      { parent_id: group.id, collapse: false, level: 1, posinset: 1, setsize: 20, tabindex: 0 }
    end

    test "expanding a group renders its children via turbo stream" do
      sign_in users(:john_doe)
      group = groups(:group_one)

      get dashboard_groups_path, params: expand_params(group), as: :turbo_stream

      assert_response :success
      assert_select "turbo-stream[action='replace'][target='group_#{group.id}']"
      assert_select "div#group_#{group.id}", count: 1
      assert_select "div#group_#{groups(:subgroup1).id}", count: 1
    end

    test "expanding a group skips building the dashboard group list" do
      sign_in users(:john_doe)
      group = groups(:group_one)

      queries = []
      callback = lambda do |*, payload|
        next if payload[:name] == "SCHEMA" || payload[:cached]
        # Ignore transaction savepoints and session store writes; only count app queries.
        next if payload[:sql].match?(/\A\s*(SAVEPOINT|RELEASE SAVEPOINT)|"sessions"/)

        queries << payload[:sql]
      end

      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
        get dashboard_groups_path, params: expand_params(group), as: :turbo_stream
      end

      assert_response :success
      assert_empty queries.grep(/without_descendants_candidates/), "authorized group list should not be queried when expanding"
      assert_empty queries.grep(/\A\s*SELECT\s+"routes"\.\*\s+FROM\s+"routes".*LIMIT/im),
                   "expanded group's route should be preloaded"
    end

    test "expanding a group the user cannot read is unauthorized" do
      sign_in users(:user_no_access)
      group = groups(:group_one)

      get dashboard_groups_path, params: expand_params(group), as: :turbo_stream

      assert_response :unauthorized
      assert_select "div#group_#{groups(:subgroup1).id}", count: 0
    end

    test "expanding a public group works for a non-member when global groups is enabled" do
      Flipper.enable(:global_groups)
      sign_in users(:user_no_access)
      group = groups(:public_group1)

      get dashboard_groups_path, params: expand_params(group).merge(public: true), as: :turbo_stream

      assert_response :success
      assert_select "div#group_#{groups(:public_group1_subgroup1).id}", count: 1
    ensure
      Flipper.disable(:global_groups)
    end

    test "expanding a public group is unauthorized for a non-member when global groups is disabled" do
      Flipper.disable(:global_groups)
      sign_in users(:user_no_access)

      get dashboard_groups_path, params: expand_params(groups(:public_group1)).merge(public: true), as: :turbo_stream

      assert_response :unauthorized
    end
  end
end

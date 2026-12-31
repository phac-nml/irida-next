# frozen_string_literal: true

require "test_helper"

module Groups
  class GroupsDashboardTest < ActionDispatch::IntegrationTest
    def setup
      @user = users(:alph_abet)

      Flipper.enable(:global_groups)
    end

    def teardown
      Flipper.disable(:global_groups)
    end

    test "can see the list of groups" do
      sign_in @user

      # Pagy's default page size is 20; create one more group than that so pagination into a
      # second page is actually exercised, instead of relying on a large block of fixtures.
      21.times do |n|
        group = Group.create!(name: "Pagination Test Group #{n + 1}",
                              path: "pagination-test-group-#{n + 1}", owner: @user)
        Member.create!(namespace: group, user: @user, created_by: @user, access_level: Member::AccessLevel::OWNER)
      end

      get dashboard_groups_path

      assert_response :success
      assert_select "h1", text: I18n.t(:'dashboard.groups.index.title')

      assert_select "div.treegrid-container" do
        assert_select "div.treegrid-row", count: 20
      end

      get dashboard_groups_path, params: { page: 2 }

      assert_response :success
      assert_select 'nav.pagy ul li a[aria-current="page"]', text: "2"
      assert_select "div.treegrid-container" do
        assert_select "div.treegrid-row", count: 3
      end

      get dashboard_groups_path, params: { page: 1 }

      assert_response :success
      assert_select 'nav.pagy ul li a[aria-current="page"]', text: "1"
      assert_select "div.treegrid-container" do
        assert_select "div.treegrid-row", count: 20
      end
    end

    test "can see the list of groups with global groups enabled" do
      sign_in @user

      get dashboard_groups_path
      assert_response :success
      assert_select "h1", text: I18n.t(:'dashboard.groups.index.title')

      assert_select "button#public-tab", count: 1

      get dashboard_groups_path(public: true)
      assert_response :success

      assert_select "div.treegrid-container" do
        assert_select "div.treegrid-row", count: 2
        assert_select "div.treegrid-row", text: /#{Regexp.escape(groups(:public_group1).name)}/
        assert_select "div.treegrid-row", text: /#{Regexp.escape(groups(:public_group2).name)}/
      end
    end

    test "cannot see tabs or public groups without membership when global groups are disabled" do
      Flipper.disable(:global_groups)
      sign_in @user

      get dashboard_groups_path
      assert_response :success

      assert_select "button#private-tab", count: 0
      assert_select "button#public-tab", count: 0

      assert_select "div.treegrid-container" do
        assert_select "div.treegrid-row", text: /#{Regexp.escape(groups(:public_group1).name)}/, count: 0
        assert_select "div.treegrid-row", text: /#{Regexp.escape(groups(:public_group2).name)}/, count: 0
      end
    end

    test "can expand parent groups to see their children" do
      sign_in users(:john_doe)
      group1 = groups(:group_one)
      subgroup1 = groups(:subgroup1)

      get dashboard_groups_path, params: { all_groups_q: { s: "name asc" } }

      assert_response :success
      assert_select "div#group_#{group1.id}", count: 1
      assert_select "div#group_#{subgroup1.id}", count: 0

      get dashboard_groups_path,
          params: {
            parent_id: group1.id,
            collapse: false,
            level: 1,
            posinset: 1,
            setsize: 20,
            tabindex: 0
          },
          as: :turbo_stream

      assert_response :success
      assert_select "turbo-stream[action='replace'][target='group_#{group1.id}']"
      assert_select "div#group_#{subgroup1.id}", count: 1
    end

    test "can create a group from listing page" do
      sign_in @user
      name = "New group from dashboard"
      path = "new-group-from-dashboard-#{SecureRandom.hex(4)}"

      get dashboard_groups_path

      assert_response :success
      assert_select "a[href='#{new_group_path}']", text: I18n.t(:'dashboard.groups.index.create_group_button')

      get new_group_path

      assert_response :success
      assert_select "h1", text: I18n.t("groups.create.title")
      assert_select "input[name='group[name]']"
      assert_select "input[name='group[path]']"

      assert_difference -> { Group.count }, 1 do
        post groups_path, params: { group: { name:, path:, description: "New group description" } }
      end

      assert_response :redirect
      follow_redirect!
      assert_response :success
      assert_select "h1", text: name
    end

    test "can search for a group by name or puid" do
      sign_in @user

      get dashboard_groups_path, params: { all_groups_q: { name_or_puid_i_cont: "group a" } }

      assert_response :success
      assert_includes response.body, groups(:group_a).name
      assert_not_includes response.body, groups(:group_b).name

      get dashboard_groups_path, params: { all_groups_q: { name_or_puid_i_cont: groups(:group_b).puid } }

      assert_response :success
      assert_not_includes response.body, groups(:group_a).name
      assert_includes response.body, groups(:group_b).name

      get dashboard_groups_path, params: { all_groups_q: { name_or_puid_i_cont: "z6z6z6" } }

      assert_response :success
      assert_select "h2", text: I18n.t(:'components.viral.pagy.empty_state.title')
      assert_select "div > span", text: I18n.t(:'components.viral.pagy.empty_state.description')
    end

    test "can search for a public group by name or puid" do
      sign_in @user

      get dashboard_groups_path,
          params: { public: "true", public_groups_q: { name_or_puid_i_cont: "public group 1" } }

      assert_response :success
      assert_includes response.body, groups(:public_group1).name
      assert_not_includes response.body, groups(:public_group2).name

      get dashboard_groups_path,
          params: { public: "true", public_groups_q: { name_or_puid_i_cont: groups(:public_group2).puid } }

      assert_response :success
      assert_not_includes response.body, groups(:public_group1).name
      assert_includes response.body, groups(:public_group2).name

      get dashboard_groups_path,
          params: { public: "true", public_groups_q: { name_or_puid_i_cont: "z6z6z6" } }

      assert_response :success
      assert_select "h2", text: I18n.t(:'components.viral.pagy.empty_state.title')
      assert_select "div > span", text: I18n.t(:'components.viral.pagy.empty_state.description')
    end

    test "lists only the top-most groups the user is a member of and reveals nested ones on expand" do
      owner = users(:john_doe)
      a = Group.create!(name: "Nested A", path: "nested-a", owner:)
      b = Group.create!(name: "Nested B", path: "nested-b", parent: a, owner:)
      c1 = Group.create!(name: "Nested C1", path: "nested-c1", parent: b, owner:)
      c2 = Group.create!(name: "Nested C2", path: "nested-c2", parent: b, owner:)
      d = Group.create!(name: "Nested D", path: "nested-d", parent: c1, owner:)
      f = Group.create!(name: "Nested F", path: "nested-f", parent: c2, owner:)
      [ c1, c2, f ].each do |group|
        Member.create!(namespace: group, user: @user, created_by: owner, access_level: Member::AccessLevel::MAINTAINER)
      end
      sign_in @user

      get dashboard_groups_path, params: { all_groups_q: { s: "name asc" }, limit: 100 }

      assert_response :success
      assert_select "div##{dom_id(c1)}", count: 1
      assert_select "div##{dom_id(c2)}", count: 1
      [ a, b, d, f ].each { |group| assert_select "div##{dom_id(group)}", count: 0 }

      get dashboard_groups_path,
          params: { parent_id: c2.id, collapse: false, level: 1, posinset: 1, setsize: 2, tabindex: 0 },
          as: :turbo_stream

      assert_response :success
      assert_select "div##{dom_id(f)}", count: 1
    end

    test "filtering renders flat list" do
      sign_in users(:john_doe)
      group1 = groups(:group_one)
      group3 = groups(:group_three)

      get dashboard_groups_path, params: { all_groups_q: { s: "name asc" } }
      assert_response :success

      assert_select "div.treegrid-container" do
        assert_select "div.treegrid-row" do
          assert_select "div.treegrid-row", text: /#{Regexp.escape(group1.name)}/ do
            assert_select "##{dom_id(group1)} button[aria-label='Expand']", count: 1
          end
          assert_select "div.treegrid-row", text: /#{Regexp.escape(group3.name)}/ do
            assert_select "##{dom_id(group3)} button[aria-label='Expand']", count: 1
          end
        end
      end

      get dashboard_groups_path,
          params: {
            all_groups_q: {
              name_or_puid_i_cont: "group",
              s: "name asc"
            },
            limit: 100
          }
      assert_response :success

      assert_select "div.treegrid-container" do
        assert_select "div.treegrid-row" do
          assert_select "div.treegrid-row", text: /#{Regexp.escape(group1.name)}/ do
            assert_select "##{dom_id(group1)} button[aria-label='Expand']", count: 0
          end
          assert_select "div.treegrid-row", text: /#{Regexp.escape(group3.name)}/ do
            assert_select "##{dom_id(group3)} button[aria-label='Expand']", count: 0
          end
        end
      end
    end

    test "should display a samples count that includes samples from shared groups and projects" do
      sign_in users(:john_doe)
      group = groups(:group_three)

      get dashboard_groups_path, params: { all_groups_q: { s: "created_at asc" } }

      assert_response :success
      assert_equal 4, group.aggregated_samples_count
      assert_select "#group_#{group.id}-samples-count", text: group.aggregated_samples_count.to_s
    end

    test "can skip to content" do
      sign_in @user

      get dashboard_groups_path

      assert_response :success
      assert_select '#main-content-link[href="#main-content"]'
      assert_select "#main-content"
    end

    test "should apply default sort when no sort specified" do
      sign_in @user

      get dashboard_groups_path

      assert_response :success
      assert_includes first_treegrid_row_text, groups(:group_a).name

      get dashboard_groups_path, params: { public: "true" }

      assert_response :success
      assert_includes first_treegrid_row_text, groups(:public_group1).name
    end

    test "should sort groups by name descending" do
      sign_in @user

      get dashboard_groups_path, params: { all_groups_q: { s: "name desc" } }

      assert_response :success
      assert_includes first_treegrid_row_text, groups(:group_b).name

      get dashboard_groups_path, params: { public: "true", public_groups_q: { s: "name desc" } }

      assert_response :success
      assert_includes first_treegrid_row_text, groups(:public_group2).name
    end

    test "should sort groups by name ascending" do
      sign_in @user

      get dashboard_groups_path, params: { all_groups_q: { s: "name asc" } }

      assert_response :success
      assert_includes first_treegrid_row_text, groups(:group_a).name

      get dashboard_groups_path, params: { public: "true", public_groups_q: { s: "name asc" } }

      assert_response :success
      assert_includes first_treegrid_row_text, groups(:public_group1).name
    end

    test "should sort groups by updated_at descending" do
      sign_in @user

      get dashboard_groups_path, params: { all_groups_q: { s: "updated_at desc" } }

      assert_response :success
      assert_includes first_treegrid_row_text, groups(:group_a).name

      get dashboard_groups_path, params: { public: "true", public_groups_q: { s: "updated_at desc" } }

      assert_response :success
      assert_includes first_treegrid_row_text, groups(:public_group1).name
    end

    test "should sort groups by updated_at ascending" do
      sign_in @user

      get dashboard_groups_path, params: { all_groups_q: { s: "updated_at asc" } }

      assert_response :success
      assert_includes first_treegrid_row_text, groups(:group_b).name

      get dashboard_groups_path, params: { public: "true", public_groups_q: { s: "updated_at asc" } }

      assert_response :success
      assert_includes first_treegrid_row_text, groups(:public_group2).name
    end

    test "should sort groups by created_at ascending" do
      sign_in @user

      get dashboard_groups_path, params: { all_groups_q: { s: "created_at asc" } }

      assert_response :success
      assert_includes first_treegrid_row_text, groups(:group_b).name

      get dashboard_groups_path, params: { public: "true", public_groups_q: { s: "created_at asc" } }

      assert_response :success
      assert_includes first_treegrid_row_text, groups(:public_group2).name
    end

    test "accessing groups index on invalid page causes pagy overflow redirect" do
      sign_in users(:john_doe)

      # Accessing page 50 (arbitrary number) when only < 50 pages exist should cause Pagy::RangeError
      # The rescue_from handler should redirect to the first page
      get dashboard_groups_path(page: 50)

      # Should be redirected to first page, dropping page and limit so Pagy falls back to its defaults
      assert_redirected_to dashboard_groups_path

      # Follow the redirect and verify it's successful
      follow_redirect!
      assert_response :success
    end

    test "accessing groups index with an invalid limit redirects to the first page with the default limit" do
      sign_in users(:john_doe)

      assert_pagy_limit_error_redirects_to_default_limit(dashboard_groups_path, "50abc")
    end

    private

    def first_treegrid_row_text
      Nokogiri::HTML(response.body).css("div.treegrid-row").first&.text.to_s # rubocop:disable Rails/ResponseParsedBody
    end
  end
end

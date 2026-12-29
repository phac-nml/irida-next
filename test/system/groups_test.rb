# frozen_string_literal: true

require "application_system_test_case"

class GroupsTest < ApplicationSystemTestCase
  def setup
    @user = users(:john_doe)
    @groups_count = @user.groups.self_and_descendant_ids.count
    @group12 = groups(:group_twelve)
    @subgroup12a = groups(:subgroup_twelve_a)
    @subgroup12aa = groups(:subgroup_twelve_a_a)
    @subgroup12b = groups(:subgroup_twelve_b)
    @group6 = groups(:group_six)
    @subgroup2 = groups(:subgroup2)
    @project31 = projects(:project31)
    @project30 = projects(:project30)
    @sample34 = samples(:sample34)
    login_as @user
    Flipper.enable(:global_groups)
  end

  def teardown
    Flipper.disable(:global_groups)
  end

  test "can create a group" do
    visit groups_url

    click_button I18n.t("general.navbar.new_dropdown.label")
    click_link I18n.t("general.navbar.new_dropdown.group")

    within %(div[data-controller="slugify"][data-controller-connected="true"]) do
      fill_in I18n.t("activerecord.attributes.group.name"), with: "New group"
      fill_in I18n.t("activerecord.attributes.group.name"), with: "New group description"
      click_on I18n.t("groups.create.submit")
    end

    assert_text I18n.t("groups.create.success")
    assert_selector "h1", text: "New group"
  end

  test "show error when creating a group with a short name" do
    visit new_group_url

    within %(div[data-controller="slugify"][data-controller-connected="true"]) do
      fill_in I18n.t("activerecord.attributes.group.name"), with: "a"
      fill_in I18n.t("activerecord.attributes.group.path"), with: "new-group"
      click_on I18n.t("groups.create.submit")
    end

    assert_text I18n.t(:'general.form.error_notification')
    assert_text "Group name is too short"
    assert_selector '[data-controller="form-error-summary"]', focused: true

    within '[data-controller="form-error-summary"]' do
      click_link "Group name is too short"
    end

    assert_selector "#group_name", focused: true
    assert_current_path "/-/groups/new"
  end

  test "show error when creating a group with a same name" do
    group2 = groups(:group_two)
    visit new_group_url

    within %(div[data-controller="slugify"][data-controller-connected="true"]) do
      fill_in I18n.t("activerecord.attributes.group.name"), with: group2.name
      click_on I18n.t("groups.create.submit")
    end

    assert_text I18n.t(:'general.form.error_notification')
    assert_text "Group name has already been taken"
    assert_selector '[data-controller="form-error-summary"]', focused: true

    within '[data-controller="form-error-summary"]' do
      click_link "Group name has already been taken"
    end

    assert_selector "#group_name", focused: true
    assert_current_path "/-/groups/new"
  end

  test "show error when creating a group with a long description" do
    visit new_group_url

    within %(div[data-controller="slugify"][data-controller-connected="true"]) do
      fill_in I18n.t("activerecord.attributes.group.name"), with: "New group"
      fill_in I18n.t("activerecord.attributes.group.description"), with: "a" * 256
      click_on I18n.t("groups.create.submit")
    end

    assert_text I18n.t(:'general.form.error_notification')
    assert_text "Description is too long"
    assert_selector '[data-controller="form-error-summary"]', focused: true

    within '[data-controller="form-error-summary"]' do
      click_link "Description is too long"
    end

    assert_selector "#group_description", focused: true
    assert_current_path "/-/groups/new"
  end

  test "show error when creating a group with a same path" do
    group2 = groups(:group_two)
    visit new_group_url

    within %(div[data-controller="slugify"][data-controller-connected="true"]) do
      fill_in I18n.t("activerecord.attributes.group.name"), with: "New group"
      fill_in I18n.t("activerecord.attributes.group.path"), with: group2.path
      click_on I18n.t("groups.create.submit")
    end

    assert_text I18n.t(:'general.form.error_notification')
    assert_text "Path has already been taken"
    assert_selector '[data-controller="form-error-summary"]', focused: true

    within '[data-controller="form-error-summary"]' do
      click_link "Path has already been taken"
    end

    assert_selector "#group_path", focused: true
    assert_current_path "/-/groups/new"
  end

  test "can create a sub-group" do
    visit group_url(groups(:group_one))
    assert_link text: I18n.t("groups.show.create_subgroup_button"), count: 1
    click_link I18n.t("groups.show.create_subgroup_button")

    within %(div[data-controller="slugify"][data-controller-connected="true"]) do
      fill_in I18n.t("activerecord.attributes.group.name"), with: "New sub-group"
      fill_in I18n.t("groups.new_subgroup.select_group"), with: "1"
      find("ul li", text: "INXT_GRP_AAAAAAAAAA").click
      fill_in "Description", with: "New sub-group description"
      click_on I18n.t("groups.new_subgroup.submit")
    end

    assert_text I18n.t("groups.create.success")
    assert_selector "h1", text: "New sub-group"
  end

  test "should have Group URL filled with parent group, when creating new sub-group" do
    group1 = groups(:group_one)
    visit group_url(group1)
    click_link I18n.t("groups.show.create_subgroup_button")

    within %(div[data-controller="slugify"][data-controller-connected="true"]) do
      assert_selector %(input[data-select2--v2-target="input"]) do |input|
        assert_equal group1.path, input["value"]
      end
    end
  end

  test "show error when creating a sub-group with a same name" do
    visit group_url(groups(:group_one))
    assert_link text: I18n.t("groups.show.create_subgroup_button"), count: 1
    click_link I18n.t("groups.show.create_subgroup_button")

    subgroup1 = groups(:subgroup1)

    within %(div[data-controller="slugify"][data-controller-connected="true"]) do
      fill_in I18n.t("activerecord.attributes.group.name"), with: subgroup1.name
      fill_in I18n.t("groups.new_subgroup.select_group"), with: "1"
      find("ul li", text: "INXT_GRP_AAAAAAAAAA").click
      click_on I18n.t("groups.new_subgroup.submit")
    end

    assert_text "Group name has already been taken"
  end

  test "show error when creating a sub-group with a same path" do
    visit group_url(groups(:group_one))
    assert_link text: I18n.t("groups.show.create_subgroup_button"), count: 1
    click_link I18n.t("groups.show.create_subgroup_button")

    subgroup1 = groups(:subgroup1)

    within %(div[data-controller="slugify"][data-controller-connected="true"]) do
      fill_in I18n.t("activerecord.attributes.group.name"), with: "New group"
      fill_in I18n.t("activerecord.attributes.group.path"), with: subgroup1.path
      fill_in I18n.t("groups.new_subgroup.select_group"), with: "1"
      find("ul li", text: "INXT_GRP_AAAAAAAAAA").click
      click_on I18n.t("groups.new_subgroup.submit")
    end

    assert_text "Path has already been taken"
  end

  test "can edit a group" do
    group_name = "Edited group"
    group_description = "Edited group description"
    visit group_url(groups(:group_one))

    click_on I18n.t("common.labels.settings")
    click_link I18n.t("common.labels.general")

    fill_in I18n.t("activerecord.attributes.group.name"), with: group_name
    fill_in I18n.t("activerecord.attributes.group.description"), with: group_description
    click_on I18n.t("groups.edit.details.submit")

    assert_text I18n.t("groups.update.success", group_name:)

    within %(turbo-frame[id="group_name_and_description_form"]) do
      assert_field I18n.t("activerecord.attributes.group.name"), with: group_name
      assert_field I18n.t("activerecord.attributes.group.description"), with: group_description
    end

    within "nav#sidebar" do
      assert_text group_name
    end

    within "#breadcrumb" do
      assert_text group_name
    end
  end

  test "show errors when group name is left empty when editing" do
    group_name = ""
    visit group_url(groups(:group_one))

    click_on I18n.t("common.labels.settings")
    click_link I18n.t("common.labels.general")

    fill_in I18n.t("activerecord.attributes.group.name"), with: group_name
    click_on I18n.t("groups.edit.details.submit")

    assert_text "Group name can't be blank"
    assert_text "Group name is too short (minimum is 3 characters)"
  end

  test "show errors when group description is too long when editing" do
    group_description = "a" * 300
    visit group_url(groups(:group_one))

    click_on I18n.t("common.labels.settings")
    click_link I18n.t("common.labels.general")

    fill_in I18n.t("activerecord.attributes.group.description"), with: group_description
    click_on I18n.t("groups.edit.details.submit")

    assert_text "Description is too long (maximum is 255 characters)"
  end

  test "can edit a group path" do
    group1 = groups(:group_one)
    visit group_url(group1)

    click_on I18n.t("common.labels.settings")
    click_link I18n.t("common.labels.general")

    fill_in I18n.t("activerecord.attributes.group.path"), with: "group-1-edited"
    click_on I18n.t("groups.edit.advanced.path.submit")

    assert_text I18n.t("groups.update.success", group_name: group1.name)
    assert_current_path "/-/groups/group-1-edited/-/edit"
  end

  test "can update visibility of parent group to public" do
    private_group = groups(:group_one)

    visit group_url(private_group)

    click_on I18n.t("common.labels.settings")
    click_link I18n.t("common.labels.general")

    assert_selector "h2", text: I18n.t("groups.edit.advanced.change_visibility.title")
    assert_selector "p", text: I18n.t("groups.edit.advanced.change_visibility.description.private")

    assert_selector "input[id='group_public_false']:checked", count: 1
    assert_selector "button[disabled]", text: I18n.t("groups.edit.advanced.change_visibility.submit")
    find("label[for='group_public_true']").click
    assert_selector "input[id='group_public_false']:checked", count: 0
    assert_selector "input[id='group_public_true']:checked", count: 1

    assert_selector "button", text: I18n.t("groups.edit.advanced.change_visibility.submit")
    click_on I18n.t("groups.edit.advanced.change_visibility.submit")

    within("#turbo-confirm") do
      assert_text I18n.t("components.confirmation.title")
      fill_in I18n.t("components.confirmation.confirm_label"), with: private_group.path
      click_on I18n.t("common.controls.confirm")
    end

    assert_text I18n.t("groups.update.success", group_name: private_group.name)
    assert_selector "p", text: I18n.t("groups.edit.advanced.change_visibility.description.public")
  end

  test "can update visibility of parent group to private" do
    public_group = groups(:public_group1)

    visit group_url(public_group)

    click_on I18n.t("common.labels.settings")
    click_link I18n.t("common.labels.general")

    assert_selector "h2", text: I18n.t("groups.edit.advanced.change_visibility.title")
    assert_selector "p", text: I18n.t("groups.edit.advanced.change_visibility.description.public")

    assert_selector "input[id='group_public_true']:checked", count: 1
    assert_selector "button[disabled]", text: I18n.t("groups.edit.advanced.change_visibility.submit")
    find("label[for='group_public_false']").click
    assert_selector "input[id='group_public_true']:checked", count: 0
    assert_selector "input[id='group_public_false']:checked", count: 1

    assert_selector "button", text: I18n.t("groups.edit.advanced.change_visibility.submit")
    click_on I18n.t("groups.edit.advanced.change_visibility.submit")

    within("#turbo-confirm") do
      assert_text I18n.t("components.confirmation.title")
      fill_in I18n.t("components.confirmation.confirm_label"), with: public_group.path
      click_on I18n.t("common.controls.confirm")
    end

    assert_text I18n.t("groups.update.success", group_name: public_group.name)
    assert_selector "p", text: I18n.t("groups.edit.advanced.change_visibility.description.private")
  end

  test "cannot update visibility of a subgroup" do
    subgroup = groups(:subgroup1)

    visit group_url(subgroup)

    click_on I18n.t("common.labels.settings")
    click_link I18n.t("common.labels.general")

    assert_no_selector "h2", text: I18n.t("groups.edit.advanced.change_visibility.title")
    assert_no_selector "p", text: I18n.t("groups.edit.advanced.change_visibility.description.private")
    assert_no_selector "p", text: I18n.t("groups.edit.advanced.change_visibility.description.public")
    assert_no_selector "button", text: I18n.t("groups.edit.advanced.change_visibility.submit")
  end

  test "show error when editing a group path and leaving it blank" do
    group1 = groups(:group_one)
    visit group_url(group1)

    click_on I18n.t("common.labels.settings")
    click_link I18n.t("common.labels.general")

    fill_in I18n.t("activerecord.attributes.group.path"), with: ""
    click_on I18n.t("groups.edit.advanced.path.submit")

    assert_text "Path can't be blank"
    assert_text "Path is too short (minimum is 3 characters)"
  end

  test "show error when editing a group with a short name" do
    group1 = groups(:group_one)
    visit group_url(group1)

    click_on I18n.t("common.labels.settings")
    click_link I18n.t("common.labels.general")

    fill_in I18n.t("activerecord.attributes.group.name"), with: "a"
    click_on I18n.t("groups.edit.details.submit")

    within "#sidebar" do
      assert_text group1.name
    end

    within "#breadcrumb" do
      assert_text group1.name
    end

    assert_text "Group name is too short"
    assert_current_path "/-/groups/group-1/-/edit"
  end

  test "show error when editing a group with a same name" do
    group1 = groups(:group_one)
    group2 = groups(:group_two)
    visit group_url(group1)

    click_on I18n.t("common.labels.settings")
    click_link I18n.t("common.labels.general")

    fill_in I18n.t("activerecord.attributes.group.name"), with: group2.name
    click_on I18n.t("groups.edit.details.submit")

    within "#sidebar" do
      assert_text group1.name
    end

    within "#breadcrumb" do
      assert_text group1.name
    end

    assert_text "Group name has already been taken"
    assert_current_path "/-/groups/group-1/-/edit"
  end

  test "show error when editing a group with a long description" do
    group1 = groups(:group_one)
    visit group_url(group1)

    click_on I18n.t("common.labels.settings")
    click_link I18n.t("common.labels.general")

    fill_in I18n.t("activerecord.attributes.group.description"), with: "a" * 256
    click_on I18n.t("groups.edit.details.submit")

    within "#sidebar" do
      assert_text group1.name
    end

    within "#breadcrumb" do
      assert_text group1.name
    end

    assert_text "Description is too long"
    assert_current_path "/-/groups/group-1/-/edit"
  end

  test "show error when editing a group with a same path" do
    group1 = groups(:group_one)
    visit group_url(group1)

    click_on I18n.t("common.labels.settings")
    click_link I18n.t("common.labels.general")

    group2 = groups(:group_two)

    fill_in I18n.t("activerecord.attributes.group.path"), with: group2.path
    click_on I18n.t("groups.edit.advanced.path.submit")

    within "#sidebar" do
      assert_text group1.name
    end

    within "#breadcrumb" do
      assert_text group1.name
    end

    assert_text "Path has already been taken"
    assert_current_path "/-/groups/group-1/-/edit"
  end

  test "can delete a group" do
    group2 = groups(:group_two)
    visit group_url(group2)

    click_on I18n.t("common.labels.settings")
    click_link I18n.t("common.labels.general")

    assert_selector "h1", text: I18n.t("common.labels.general")
    assert_selector "h2", text: I18n.t("groups.edit.advanced.title")
    click_on I18n.t("groups.edit.advanced.delete.submit")

    within("#turbo-confirm") do
      assert_text I18n.t("components.confirmation.title")
      assert_text I18n.t("groups.edit.advanced.delete.confirm.warning.subgroups_count", count: 0)
      assert_text I18n.t("groups.edit.advanced.delete.confirm.warning.projects_count", count: 0)
      assert_text I18n.t("groups.edit.advanced.delete.confirm.warning.samples_count", count: 0)
      fill_in I18n.t("components.confirmation.confirm_label"), with: group2.path
      click_on I18n.t("common.controls.confirm")
    end

    assert_text I18n.t("groups.destroy.success", group_name: group2.name)
    assert_selector "h1", text: I18n.t("dashboard.groups.index.title")
    assert_no_text group2.name, exact: true
  end

  test "can transfer a group" do
    group1 = groups(:group_one)
    group3 = groups(:group_three)
    visit group_url(group1)

    click_on I18n.t("common.labels.settings")
    click_link I18n.t("common.labels.general")

    assert_selector "h2", text: I18n.t("groups.edit.advanced.transfer.title")
    within %(form[action="/group-1/transfer"]) do
      assert_selector "button[type=submit]:disabled"
      find_field(I18n.t("groups.edit.advanced.transfer.new_parent_id")).click
      find("li[data-label='#{group3.name}']").click
      assert_selector "button[type=submit]:not(:disabled)"
      click_on I18n.t("groups.edit.advanced.transfer.submit")
    end

    within("#turbo-confirm") do
      assert_text I18n.t("components.confirmation.title")
      fill_in I18n.t("components.confirmation.confirm_label"), with: group1.path
      click_on I18n.t("common.controls.confirm")
    end

    assert_text I18n.t("groups.transfer.success")
  end

  test "empty state of transfer group" do
    group1 = groups(:group_one)
    visit group_url(group1)

    click_on I18n.t("common.labels.settings")
    click_link I18n.t("common.labels.general")

    assert_selector "h2", text: I18n.t("groups.edit.advanced.transfer.title")
    within %(form[action="/group-1/transfer"]) do
      find_field(I18n.t("groups.edit.advanced.transfer.new_parent_id")).click
      fill_in I18n.t("groups.edit.advanced.transfer.new_parent_id"), with: "invalid project name or puid"
      assert_text I18n.t(:'groups.edit.advanced.transfer.empty_state')
    end
  end

  test "user with maintainer access should not be able to see the transfer group section" do
    user = users(:marie_dupont)
    login_as user

    visit group_url(groups(:group_one))

    click_on I18n.t("common.labels.settings", locale: user.locale)
    click_link I18n.t("common.labels.general", locale: user.locale)

    assert_selector "h3", text: I18n.t("groups.edit.advanced.transfer.title", locale: user.locale), count: 0
  end

  test "cannot transfer group into same namespace" do
    group = groups(:group_one)
    visit group_url(group)

    click_on I18n.t("common.labels.settings")
    click_link I18n.t("common.labels.general")

    assert_selector "h2", text: I18n.t("groups.edit.advanced.transfer.title")

    within %(form[action="/group-1/transfer"]) do
      assert_no_selector "option[value='#{group.id}']"
    end
  end

  test "cannot create subgroup" do
    login_as users(:ryan_doe)

    visit group_url(groups(:group_one))

    assert_selector "a", text: I18n.t("groups.show.create_subgroup_button"), count: 0
  end

  test "cannot see settings" do
    login_as users(:ryan_doe)
    visit group_url(groups(:group_one))

    assert_selector "a", text: I18n.t("common.labels.settings"), count: 0
  end

  test "can view settings but cannot delete a group" do
    user = users(:marie_dupont)
    login_as user
    visit group_url(groups(:group_one))

    click_on I18n.t("common.labels.settings", locale: user.locale)
    click_link I18n.t("common.labels.general", locale: user.locale)

    assert_selector "a", text: I18n.t("groups.edit.advanced.delete.submit", locale: user.locale), count: 0
  end

  test "can view group" do
    visit group_url(groups(:group_one))

    assert_selector "h1", text: "Group 1"
  end

  test "can not view group" do
    login_as users(:user_no_access)
    group = groups(:david_doe_group_four)
    visit group_url(group)

    assert_text I18n.t("action_policy.policy.group.read?", name: group.name)
  end

  test "uploader access level cannot view group" do
    login_as users(:groupJeff_bot)
    group = groups(:group_jeff)
    visit group_url(group)

    assert_text I18n.t("action_policy.policy.group.read?", name: group.name)
  end

  test "visiting the show" do
    @group = groups(:group_one)
    visit group_url(@group)
    assert_selector "h1", text: @group.name

    assert_selector 'button[aria-selected="true"]', text: I18n.t(:'groups.show.tabs.subgroups_and_projects')
    assert_selector "div.treegrid-row", count: 8
    assert_no_link exact_text: I18n.t(:'components.viral.pagy.pagination_component.next')
  end

  test "displays populated shared namespaces" do
    @group = groups(:group_six)
    visit group_url(@group)
    click_on I18n.t(:'groups.show.tabs.shared_namespaces')
    assert_selector 'button[aria-selected="true"]', text: I18n.t(:'groups.show.tabs.shared_namespaces')
    assert_selector "div.treegrid-row", count: 1
    assert_text groups(:subgroup2).name
  end

  test "displays empty shared namespaces" do
    @group = groups(:group_eight)
    visit group_url(@group)
    click_on I18n.t(:'groups.show.tabs.shared_namespaces')
    assert_selector "div.treegrid-row", count: 0
    assert_text I18n.t("groups.show.shared_namespaces.no_shared.title")
  end

  test "search subgroups and projects" do
    @group = groups(:group_one)
    visit group_url(@group)
    assert_text I18n.t(:'components.viral.pagy.pagination_component.next')
    fill_in I18n.t("groups.show.search.placeholder"), with: "project 2"
    find("input.t-search-component").send_keys(:return)

    assert_selector "div.treegrid-row", count: 5
  end

  test "filtering renders flat list for subgroups and projects" do
    group12 = groups(:group_twelve)
    subgroup12a = groups(:subgroup_twelve_a)
    subgroup12b = groups(:subgroup_twelve_b)
    subgroup12aa = groups(:subgroup_twelve_a_a)

    visit group_url(group12)

    within("div.treegrid-container") do
      assert_selector "div.treegrid-row", count: 2
      within("#group_#{subgroup12a.id}") do
        assert_text subgroup12a.name
        assert_selector "svg.caret-right-icon"
      end

      within("#group_#{subgroup12b.id}") do
        assert_text subgroup12b.name
        assert_selector "svg.caret-right-icon"
      end

      assert_no_text subgroup12aa.name
    end

    fill_in I18n.t("groups.show.search.placeholder"), with: "subgroup"
    find("input.t-search-component").send_keys(:return)

    # Wait for search results and flat list rendering by verifying groups appear
    # and their rows no longer have expand buttons
    within("#group_#{subgroup12a.id}") do
      assert_text subgroup12a.name
      assert_no_selector 'button[data-action*="toggle-expand"]'
    end

    within("#group_#{subgroup12b.id}") do
      assert_text subgroup12b.name
      assert_no_selector 'button[data-action*="toggle-expand"]'
    end

    within("#group_#{subgroup12aa.id}") do
      assert_text subgroup12aa.name
      assert_no_selector 'button[data-action*="toggle-expand"]'
    end
  end

  test "filter shared groups and projects by puid" do
    subgroup3 = groups(:subgroup3)
    visit group_url(@group6)

    click_on I18n.t(:'groups.show.tabs.shared_namespaces')

    within("div.treegrid-container") do
      assert_selector "div.treegrid-row", count: 1
      within("#group_#{@subgroup2.id}") do
        assert_text @subgroup2.name
        assert_selector "svg.caret-right-icon"
      end
      assert_no_text subgroup3.name
      assert_no_selector "div.treegrid-row#group_#{subgroup3.id}"
    end

    input_field = find("input.t-search-component")
    input_field.fill_in with: subgroup3.puid
    input_field.send_keys(:return)

    within("div.treegrid-container") do
      assert_selector "div.treegrid-row", count: 1
      assert_text subgroup3.name
      assert_no_selector "svg.caret-right-icon"
    end
  end

  test "filtering renders flat list for shared groups and projects" do
    visit group_url(@group6)

    click_on I18n.t(:'groups.show.tabs.shared_namespaces')

    within("div.treegrid-container") do
      assert_selector "div.treegrid-row", count: 1
      within("#group_#{@subgroup2.id}") do
        assert_text @subgroup2.name
        assert_selector "svg.caret-right-icon"
      end

      subgroup_num = 3
      7.times do
        assert_no_text "Subgroup #{subgroup_num}"
        subgroup_num += 1
      end
    end

    input_field = find("input.t-search-component")
    input_field.fill_in with: "subgroup"
    input_field.send_keys(:return)

    within("div.treegrid-container") do
      assert_selector "div.treegrid-row", count: 8
      assert_text @subgroup2.name

      subgroup_num = 3
      7.times do
        assert_text "Subgroup #{subgroup_num}"
        subgroup_num += 1
      end

      assert_no_selector "svg.caret-right-icon"
    end
  end

  test "displays empty state result after filtering subgroups and projects" do
    visit group_url(@group6)

    assert_no_text I18n.t("groups.show.subgroups.no_subgroups.title")
    assert_no_text I18n.t("groups.show.subgroups.no_subgroups.description")

    input_field = find("input.t-search-component")
    input_field.fill_in with: "invalid filter"
    input_field.send_keys(:return)

    assert_selector "div.treegrid-row", count: 0

    assert_text I18n.t("components.viral.pagy.empty_state.title")
    assert_text I18n.t("components.viral.pagy.empty_state.description")
  end

  test "displays empty state result after filtering shared namespaces" do
    visit group_url(@group6)

    click_on I18n.t(:'groups.show.tabs.shared_namespaces')

    assert_no_text I18n.t("groups.show.shared_namespaces.no_shared.title")
    assert_no_text I18n.t("groups.show.shared_namespaces.no_shared.description")

    assert_text @subgroup2.puid

    assert_selector "input.t-search-component"
    input_field = find("input.t-search-component")
    input_field.fill_in with: "invalid filter"
    input_field.send_keys(:return)

    assert_selector "div.treegrid-row", count: 0
    assert_text I18n.t("components.viral.pagy.empty_state.title")
    assert_text I18n.t("components.viral.pagy.empty_state.description")
  end

  test "should display a samples count that includes samples from shared groups and projects" do
    group_three = groups(:group_three)
    subgroup1 = groups(:subgroup1)
    visit group_url(group_three)

    assert_selector "h1", text: group_three.name

    assert_no_text "#{I18n.t(:'groups.show.information.number_of_samples')} #{group_three.samples_count}"
    assert_text "#{I18n.t(:'groups.show.information.number_of_samples')} #{group_three.aggregated_samples_count}"

    click_on I18n.t(:'groups.show.tabs.shared_namespaces')

    assert_equal 3, subgroup1.aggregated_samples_count

    within("#group_#{subgroup1.id}-samples-count") do
      assert_text subgroup1.aggregated_samples_count
    end
  end

  test "should display shared public group on the shared namespaces tab for a private group" do
    # Create a new private group
    valid_params = { name: "New Private Group", path: "new-private-group", parent_id: nil }
    new_group = Groups::CreateService.new(@user, valid_params).execute

    # Share the public group with the new group
    public_group = groups(:public_group1)
    GroupLinks::GroupLinkService.new(
      @user,
      public_group,
      {
        group_id: new_group.id,
        group_access_level: Member::AccessLevel::GUEST
      }
    ).execute

    visit group_url(new_group)
    click_on I18n.t(:'groups.show.tabs.shared_namespaces')

    assert_selector 'button[aria-selected="true"]', text: I18n.t(:'groups.show.tabs.shared_namespaces')

    within("div.treegrid-container") do
      assert_selector "div.treegrid-row", count: 1
      within("#group_#{public_group.id}") do
        assert_text public_group.name
      end
    end
  end
end

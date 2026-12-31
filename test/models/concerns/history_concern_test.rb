# frozen_string_literal: true

require "test_helper"

class HistoryConcernTest < ActiveSupport::TestCase
  test "get project logidze log data without changes" do
    project = projects(:project1)

    project.namespace.create_logidze_snapshot!

    entry = project.namespace.log_data_without_changes.sole

    # the snapshot timestamp comes from the database clock, so compare it with a tolerance
    assert_in_delta Time.current, entry.delete(:updated_at), 2.seconds
    assert_equal({ version: 1, user: "System", restored: false, deleted: false, transferred: false }, entry)
  end

  test "get project logidze log data with changes" do
    project = projects(:project1)
    project.namespace.create_logidze_snapshot!

    project.namespace.name = "Project 1 Modified"
    project.namespace.save!
    project.namespace.create_logidze_snapshot!

    assert project.namespace.reload_log_data.versions.length == 2

    version = 1
    log_data = project.namespace.log_data_with_changes(version)

    assert log_data.is_a?(Hash)

    assert_equal version, log_data[:version]
    assert_equal "System", log_data[:user]
    assert_not_nil log_data[:changes_from_prev_version]
    assert_not_nil log_data[:previous_version]
  end

  test "get project logidze log data with delete and restore actions" do
    project = projects(:project1)
    project.namespace.create_logidze_snapshot!

    project.namespace.destroy
    project.namespace.create_logidze_snapshot!

    Project.restore(project.id, recursive: true)
    project.namespace.create_logidze_snapshot!

    assert project.namespace.reload_log_data.versions.length == 3

    log_data = project.namespace.log_data_without_changes

    assert log_data.is_a?(Array)

    assert log_data[0][:version] == 1
    assert_equal "System", log_data[0][:user]
    assert_equal false, log_data[0][:deleted]
    assert_equal false, log_data[0][:restored]

    assert log_data[1][:version] == 2
    assert_equal "System", log_data[1][:user]
    assert_equal true, log_data[1][:deleted]
    assert_equal false, log_data[1][:restored]

    assert log_data[2][:version] == 3
    assert_equal "System", log_data[2][:user]
    assert_equal false, log_data[2][:deleted]
    assert_equal true, log_data[2][:restored]
  end

  test "get sample logidze log data without changes" do
    sample = samples(:sample1)

    sample.create_logidze_snapshot!

    entry = sample.log_data_without_changes.sole

    # the snapshot timestamp comes from the database clock, so compare it with a tolerance
    assert_in_delta Time.current, entry.delete(:updated_at), 2.seconds
    assert_equal({ version: 1, user: "System", restored: false, deleted: false, transferred: false }, entry)
  end

  test "get group logidze log data without changes" do
    group = groups(:group_one)

    group.create_logidze_snapshot!

    entry = group.log_data_without_changes.sole

    # the snapshot timestamp comes from the database clock, so compare it with a tolerance
    assert_in_delta Time.current, entry.delete(:updated_at), 2.seconds
    assert_equal({ version: 1, user: "System", restored: false, deleted: false, transferred: false }, entry)
  end

  test "get sample logidze log data with changes" do
    sample = samples(:sample1)

    sample.create_logidze_snapshot!

    sample.name = "Project 1 Sample 1 Modified"
    sample.save!
    sample.create_logidze_snapshot!

    assert sample.reload_log_data.versions.length == 2

    version = 1
    log_data = sample.log_data_with_changes(version)

    assert log_data.is_a?(Hash)

    assert_equal version, log_data[:version]
    assert_equal "System", log_data[:user]
    assert_not_nil log_data[:changes_from_prev_version]
    assert_not_nil log_data[:previous_version]
  end

  test "get group logidze log data with changes" do
    group = groups(:group_one)

    group.create_logidze_snapshot!

    group.name = "Group 1 Modified"
    group.save!
    group.create_logidze_snapshot!

    assert group.reload_log_data.versions.length == 2

    version = 1
    log_data = group.log_data_with_changes(version)

    assert log_data.is_a?(Hash)

    assert_equal version, log_data[:version]
    assert_equal "System", log_data[:user]
    assert_not_nil log_data[:changes_from_prev_version]
    assert_not_nil log_data[:previous_version]
  end

  test "get sample logidze log data with delete and restore actions" do
    sample = samples(:sample1)

    sample.create_logidze_snapshot!

    sample.destroy
    sample.create_logidze_snapshot!

    Sample.restore(sample.id, recursive: true)
    sample.create_logidze_snapshot!

    assert sample.reload_log_data.versions.length == 3

    log_data = sample.log_data_without_changes

    assert log_data.is_a?(Array)

    assert log_data[0][:version] == 1
    assert_equal "System", log_data[0][:user]
    assert_equal false, log_data[0][:deleted]
    assert_equal false, log_data[0][:restored]

    assert log_data[1][:version] == 2
    assert_equal "System", log_data[1][:user]
    assert_equal true, log_data[1][:deleted]
    assert_equal false, log_data[1][:restored]

    assert log_data[2][:version] == 3
    assert_equal "System", log_data[2][:user]
    assert_equal false, log_data[2][:deleted]
    assert_equal true, log_data[2][:restored]
  end

  test "get group logidze log data with delete and restore actions" do
    group = groups(:group_one)

    group.create_logidze_snapshot!

    group.destroy
    group.create_logidze_snapshot!

    Group.restore(group.id, recursive: true)
    group.create_logidze_snapshot!

    assert group.reload_log_data.versions.length == 3

    log_data = group.log_data_without_changes

    assert log_data.is_a?(Array)
    assert log_data[0][:version] == 1
    assert_equal "System", log_data[0][:user]
    assert_equal false, log_data[0][:deleted]
    assert_equal false, log_data[0][:restored]

    assert log_data[1][:version] == 2
    assert_equal "System", log_data[1][:user]
    assert_equal true, log_data[1][:deleted]
    assert_equal false, log_data[1][:restored]

    assert log_data[2][:version] == 3
    assert_equal "System", log_data[2][:user]
    assert_equal false, log_data[2][:deleted]
    assert_equal true, log_data[2][:restored]
  end

  test "log data shows the email of the user responsible for a version" do
    user = users(:john_doe)
    group = groups(:group_one)
    group.create_logidze_snapshot!

    Logidze.with_responsible(user.id) { group.update!(name: "Group 1 Modified") }

    assert_equal [ "System", user.email ], group.log_data_without_changes.pluck(:user)
    assert_equal user.email, group.log_data_with_changes(2)[:user]
  end

  test "log data with changes merges earlier changes into the previous version" do
    group = groups(:group_one)
    group.create_logidze_snapshot!

    group.update!(name: "Group 1 Modified")
    group.update!(description: "Modified description")

    changes = group.log_data_with_changes(3)

    assert_equal({ "description" => "Modified description" }, changes[:changes_from_prev_version].slice("description"))
    assert_equal "Group 1 Modified", changes[:previous_version]["name"]
    assert_not changes[:previous_version].key?("id")
  end

  test "log data with changes formats deleted_at with the default time format" do
    group = groups(:group_one)
    group.create_logidze_snapshot!

    group.destroy
    deleted_at = group.deleted_at
    # log data is reloaded through the default scope, so the group must be restored to read it
    Group.restore(group.id, recursive: true)

    changes = group.log_data_with_changes(2)

    assert_equal I18n.l(deleted_at.utc.to_datetime), changes[:changes_from_prev_version]["deleted_at"]
  end
end

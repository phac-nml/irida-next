# frozen_string_literal: true

require "test_helper"

class SortableQueryTest < ActiveSupport::TestCase
  setup do
    @project = projects(:project1)
  end

  test "sort= parses column and direction correctly" do
    query = Sample::Query.new(project_ids: [ @project.id ], sort: "name asc")
    assert_equal "name", query.column
    assert_equal "asc", query.direction
  end

  test "sort= falls back to the default sort when blank" do
    query = Sample::Query.new(project_ids: [ @project.id ], sort: "")
    assert_equal "updated_at", query.column
    assert_equal "desc", query.direction
  end

  test "sort= with only a direction sorts updated_at in that direction" do
    query = Sample::Query.new(project_ids: [ @project.id ], sort: "asc")
    assert_equal "updated_at", query.column
    assert_equal "asc", query.direction
  end

  test "sort= converts metadata_ prefix to metadata. dot notation" do
    query = Sample::Query.new(project_ids: [ @project.id ], sort: "metadata_custom_field desc")
    assert_equal "metadata.custom_field", query.column
    assert_equal "desc", query.direction
  end

  test "sort= handles space-containing field names using rpartition" do
    query = Sample::Query.new(project_ids: [ @project.id ], sort: "metadata_field with spaces asc")
    assert_equal "metadata.field with spaces", query.column
    assert_equal "asc", query.direction
  end
end

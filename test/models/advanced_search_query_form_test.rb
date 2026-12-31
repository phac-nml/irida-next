# frozen_string_literal: true

require "test_helper"

class AdvancedSearchQueryFormTest < ActiveSupport::TestCase
  # Subclass that declares groups but none of the class-level configuration
  # (`query_for`, `filter_by`, `validates_filter_ids`) or `search_group_class`.
  class UnconfiguredQuery < AdvancedSearchQueryForm
    attribute :groups, default: -> { [] }
  end

  test "human_attribute_name translates indexed condition attributes with 1-based group and condition numbers" do
    assert_equal "Group 1 Condition 3 Field",
                 Sample::Query.human_attribute_name("groups_attributes[0].conditions_attributes[2].field")
    assert_equal "Group 2 Condition 1 Value",
                 Sample::Query.human_attribute_name("groups_attributes[1].conditions_attributes[0].value", nil)
  end

  test "human_attribute_name does not mutate the passed options" do
    options = { default: "Fallback" }

    Sample::Query.human_attribute_name("groups_attributes[0].conditions_attributes[0].operator", options)

    assert_equal({ default: "Fallback" }, options)
  end

  test "human_attribute_name falls back to the default translation for other attributes" do
    assert_equal "Direction", Sample::Query.human_attribute_name("direction")
    assert_equal "Direction", Sample::Query.human_attribute_name(:direction)
    assert_equal "Extra",
                 Sample::Query.human_attribute_name("groups_attributes[0].conditions_attributes[0].field.extra")
  end

  test "column validation only allows the configured columns plus metadata columns" do
    query = Sample::Query.new(project_ids: [ projects(:project1).id ], sort: "metadata_some_field asc")
    assert query.valid?

    query.column = "not_a_column"
    assert_not query.valid?
    assert query.errors.added?(:column, :inclusion, value: "not_a_column")

    query.column = nil
    assert_not query.valid?
    assert query.errors.added?(:column, :inclusion, value: nil)
  end

  test "unconfigured subclasses raise NotImplementedError for required hooks" do
    query = UnconfiguredQuery.new

    { filter_column: "Define filter_column or call filter_by",
      filter_ids: "Define filter_ids or call validates_filter_ids/filter_by",
      model_class: "Define model_class or call query_for",
      search_group_class: "Define search_group_class" }.each do |method_name, message|
      error = assert_raises(NotImplementedError) { query.send(method_name) }
      assert_equal "#{message} in #{UnconfiguredQuery.name}", error.message
    end
  end

  test "search_scope uses the provided scope or falls back to the model class" do
    project = projects(:project1)
    scope = Sample.where(name: samples(:sample1).name)

    assert_equal scope, Sample::Query.new(project_ids: [ project.id ], scope:).send(:search_scope)
    assert_equal Sample, Sample::Query.new(project_ids: [ project.id ]).send(:search_scope)
  end
end

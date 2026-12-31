# frozen_string_literal: true

require "test_helper"

module AdvancedSearch
  class FormTest < ActiveSupport::TestCase
    # Minimal includer relying on the concern's default class lookup: the group and
    # condition classes are resolved as siblings of the including class (FormTest::*).
    class SearchCondition
      include ActiveModel::Model
      include ActiveModel::Attributes

      attribute :field, :string
      attribute :operator, :string
      attribute :value
    end

    class SearchGroup
      include ActiveModel::Model
      include ActiveModel::Attributes

      attribute :conditions, default: -> { [] }
    end

    class Query
      include ActiveModel::Model
      include ActiveModel::Attributes
      include AdvancedSearch::Form

      attribute :groups, default: -> { [] }
    end

    setup do
      @project = projects(:project1)
    end

    test "advanced_query? returns false when groups are empty" do
      query = Sample::Query.new(
        project_ids: [ @project.id ],
        groups: []
      )
      assert_not query.advanced_query?
    end

    test "advanced_query? returns true when groups are present" do
      query = Sample::Query.new(
        project_ids: [ @project.id ],
        groups: [ Sample::SearchGroup.new(conditions: [ Sample::SearchCondition.new(field: "name", operator: "=",
                                                                                  value: "test") ]) ]
      )
      assert query.advanced_query?
    end

    test "groups_attributes= parses nested attributes into SearchGroup and SearchCondition objects" do
      query = Sample::Query.new(project_ids: [ @project.id ])
      nested_attributes = {
        "0" => {
          "conditions_attributes" => {
            "0" => { "field" => "name", "operator" => "=", "value" => "sample1" },
            "1" => { "field" => "puid", "operator" => "contains", "value" => "test" }
          }
        },
        "1" => {
          "conditions_attributes" => {
            "0" => { "field" => "created_at", "operator" => ">=", "value" => "2024-01-01" }
          }
        }
      }

      query.groups_attributes = nested_attributes

      assert_equal 2, query.groups.length
      assert_equal 2, query.groups[0].conditions.length
      assert_equal "name", query.groups[0].conditions[0].field
      assert_equal "=", query.groups[0].conditions[0].operator
      assert_equal "sample1", query.groups[0].conditions[0].value
      assert_equal 1, query.groups[1].conditions.length
      assert_equal "created_at", query.groups[1].conditions[0].field
    end

    test "groups_attributes= accepts sparse group and condition keys in submitted order" do
      nested_attributes = {
        "3" => {
          "conditions_attributes" => {
            "4" => { "field" => "name", "operator" => "in", "value" => %w[first second] },
            "7" => { "field" => "created_at", "operator" => "between", "value" => %w[2024-01-01 2024-12-31] }
          }
        },
        "9" => {
          "conditions_attributes" => {
            "2" => { "field" => "name", "operator" => "=", "value" => "third" }
          }
        }
      }
      expected = nested_attributes.values.map { |group| group["conditions_attributes"].values }

      [ Sample::Query, WorkflowExecution::Query ].each do |query_class|
        query = query_class.new(groups_attributes: nested_attributes)

        assert_equal expected, query.groups.map { |group| group.conditions.map(&:attributes) }, query_class.name
      end
    end

    test "groups_attributes= defaults to SearchGroup and SearchCondition classes in the includer's namespace" do
      query = Query.new(groups_attributes: {
                          "0" => { "conditions_attributes" => {
                            "0" => { "field" => "name", "operator" => "=", "value" => "sample1" }
                          } }
                        })

      assert query.advanced_query?
      assert_instance_of SearchGroup, query.groups.sole
      condition = query.groups.sole.conditions.sole
      assert_instance_of SearchCondition, condition
      assert_equal({ "field" => "name", "operator" => "=", "value" => "sample1" }, condition.attributes)
    end
  end
end

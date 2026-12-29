# frozen_string_literal: true

require "test_helper"

class AdvancedSearchConditionTest < ActiveSupport::TestCase
  test "empty? returns true when field, operator, and value are all blank" do
    assert AdvancedSearchCondition.new(field: "", operator: "", value: "").empty?
  end

  test "empty? returns false when any of field, operator, or value is present" do
    assert_not AdvancedSearchCondition.new(field: "name", operator: "", value: "").empty?
    assert_not AdvancedSearchCondition.new(field: "", operator: "=", value: "").empty?
    assert_not AdvancedSearchCondition.new(field: "", operator: "", value: "test").empty?
  end

  test "empty? treats whitespace-only and nil values as blank" do
    assert AdvancedSearchCondition.new(field: "", operator: "", value: "   ").empty?
    assert AdvancedSearchCondition.new(field: nil, operator: nil, value: nil).empty?
  end

  test "empty? treats an array value as empty only when it has no non-blank entries" do
    assert AdvancedSearchCondition.new(field: "", operator: "", value: []).empty?
    assert AdvancedSearchCondition.new(field: "", operator: "", value: [ nil, "" ]).empty?
    assert_not AdvancedSearchCondition.new(field: "", operator: "", value: [ "test" ]).empty?
    assert_not AdvancedSearchCondition.new(field: "", operator: "", value: [ nil, "test" ]).empty?
  end

  test "from_value and to_value expose the range bounds for validation errors" do
    condition = AdvancedSearchCondition.new(field: "created_at", operator: "between", value: %w[2024-01-01 2024-12-31])

    assert_equal "2024-01-01", condition.read_attribute_for_validation(:from_value)
    assert_equal "2024-12-31", condition.read_attribute_for_validation(:to_value)
  end

  test "from_value and to_value are nil when there is no value" do
    condition = AdvancedSearchCondition.new(field: "created_at", operator: "between")

    assert_nil condition.read_attribute_for_validation(:from_value)
    assert_nil condition.read_attribute_for_validation(:to_value)
  end
end

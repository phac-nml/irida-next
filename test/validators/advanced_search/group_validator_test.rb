# frozen_string_literal: true

require "test_helper"

module AdvancedSearch
  class GroupValidatorTest < ActiveSupport::TestCase
    class DummyGroupValidator < AdvancedSearch::GroupValidator
      private

      def allowed_fields
        %w[name created_at byte_size state]
      end

      def date_fields
        %w[created_at]
      end

      def numeric_fields
        %w[byte_size]
      end
    end

    class DummyCondition
      include ActiveModel::Validations

      attr_accessor :field, :operator, :value

      def start_value
        value&.[](0)
      end

      def end_value
        value&.[](1)
      end

      def initialize(field:, operator:, value:)
        @field = field
        @operator = operator
        @value = value
      end
    end

    class DummyGroup
      include ActiveModel::Validations

      attr_accessor :conditions

      def initialize(conditions:)
        @conditions = conditions
      end

      def empty?
        conditions.all? do |condition|
          condition.field.blank? && condition.operator.blank? && condition.value.blank?
        end
      end
    end

    class DummyRecord
      include ActiveModel::Validations

      attr_accessor :groups

      validates_with DummyGroupValidator

      def initialize(groups:)
        @groups = groups
      end
    end

    test "allows structurally empty search with no groups" do
      record = DummyRecord.new(groups: [])

      assert record.valid?
    end

    test "rejects empty search with single empty group" do
      record = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "", operator: "", value: "") ]) ]
      )

      assert_not record.valid?
      assert record.errors.added?(:base, :invalid)
    end

    test "rejects structurally empty search with groups but no conditions" do
      record = DummyRecord.new(groups: [ DummyGroup.new(conditions: []) ])

      assert_not record.valid?
      assert record.errors.added?(:base, :invalid)
    end

    test "rejects invalid field names and bubbles up group/record errors" do
      record = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "bad_field", operator: "=", value: "x") ]) ]
      )

      assert_not record.valid?
      assert record.errors.added?(:base, :invalid)

      group = record.groups.first
      condition = group.conditions.first

      assert condition.errors.added?(:field, :not_a_metadata)
    end

    test "accepts metadata.* fields" do
      record = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "metadata.custom", operator: "=", value: "x") ]) ]
      )

      assert record.valid?
    end

    test "validates blank field/operator/value for non-exists operators" do
      record2 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "name", operator: "=", value: "") ]) ]
      )

      assert_not record2.valid?
      condition = record2.groups.first.conditions.first
      assert condition.errors.added?(:value, :blank)
    end

    test "allows blank value for exists/not_exists operators" do
      record = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "name", operator: "exists", value: "") ]) ]
      )

      assert record.valid?
    end

    test "treats blank arrays as blank value" do
      record = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "name", operator: "in", value: [ nil, "" ]) ]) ]
      )

      assert_not record.valid?
      condition = record.groups.first.conditions.first
      assert condition.errors.added?(:value, :blank)
    end

    test "validates all standard text field dropdown operators when metadata operators are enabled" do
      Flipper.enable(:advanced_search_metadata_operators)

      {
        "=" => "sample",
        "!=" => "sample",
        "<=" => "10",
        ">=" => "10",
        "contains" => "sam",
        "not_contains" => "zzz",
        "exists" => "",
        "not_exists" => "",
        "in" => %w[sample other],
        "not_in" => %w[sample other],
        "starts_with" => "sam",
        "ends_with" => "ple",
        "between" => %w[a z]
      }.each do |operator, value|
        assert_valid_condition(field: "name", operator:, value:)
      end
    ensure
      Flipper.disable(:advanced_search_metadata_operators)
    end

    test "validates all standard enum field dropdown operators" do
      {
        "=" => "active",
        "!=" => "archived",
        "in" => %w[active archived],
        "not_in" => %w[active archived]
      }.each do |operator, value|
        assert_valid_condition(field: "state", operator:, value:)
      end
    end

    test "validates all numeric field dropdown operators" do
      {
        "=" => "10",
        "!=" => "10",
        "<=" => "10",
        ">=" => "10",
        "in" => %w[10 20],
        "not_in" => %w[10 20],
        "between" => %w[10 20]
      }.each do |operator, value|
        assert_valid_condition(field: "byte_size", operator:, value:)
      end
    end

    test "validates all date field dropdown operators" do
      {
        "=" => "2024-01-01",
        "!=" => "2024-01-01",
        "<=" => "2024-01-01",
        ">=" => "2024-01-01",
        "exists" => "",
        "not_exists" => "",
        "between" => %w[2024-01-01 2024-12-31]
      }.each do |operator, value|
        assert_valid_condition(field: "created_at", operator:, value:)
      end
    end

    test "validates all metadata enum dropdown operators" do
      Flipper.enable(:advanced_search_metadata_operators)

      {
        "text_equals" => "assembly",
        "text_not_equals" => "assembly",
        "text_in" => %w[assembly pe],
        "text_not_in" => %w[assembly pe]
      }.each do |operator, value|
        assert_valid_condition(field: "metadata.sample_type", operator:, value:)
      end
    ensure
      Flipper.disable(:advanced_search_metadata_operators)
    end

    test "validates metadata text field dropdown operators" do
      Flipper.enable(:advanced_search_metadata_operators)

      {
        "text_equals" => "sample",
        "text_not_equals" => "sample",
        "text_contains" => "sam",
        "text_not_contains" => "zzz",
        "text_in" => %w[sample other],
        "text_not_in" => %w[sample other],
        "text_starts_with" => "sam",
        "text_ends_with" => "ple",
        "text_between" => %w[a z]
      }.each do |operator, value|
        assert_valid_condition(field: "metadata.custom_text", operator:, value:)
      end
    ensure
      Flipper.disable(:advanced_search_metadata_operators)
    end

    test "validates metadata numeric field dropdown operators" do
      Flipper.enable(:advanced_search_metadata_operators)

      {
        "numeric_equals" => "10",
        "numeric_not_equals" => "10",
        "numeric_less_than_equals" => "10",
        "numeric_greater_than_equals" => "10",
        "numeric_exists" => "",
        "numeric_not_exists" => "",
        "numeric_between" => %w[10 20]
      }.each do |operator, value|
        assert_valid_condition(field: "metadata.custom_number", operator:, value:)
      end
    ensure
      Flipper.disable(:advanced_search_metadata_operators)
    end

    test "validates metadata date field dropdown operators" do
      Flipper.enable(:advanced_search_metadata_operators)

      {
        "date_equals" => "2024-01-01",
        "date_not_equals" => "2024-01-01",
        "date_less_than_equals" => "2024-01-01",
        "date_greater_than_equals" => "2024-01-01",
        "date_exists" => "",
        "date_not_exists" => "",
        "date_between" => %w[2024-01-01 2024-12-31]
      }.each do |operator, value|
        assert_valid_condition(field: "metadata.custom_date", operator:, value:)
      end
    ensure
      Flipper.disable(:advanced_search_metadata_operators)
    end

    test "validates metadata existence dropdown operators" do
      Flipper.enable(:advanced_search_metadata_operators)

      %w[exists not_exists].each do |operator|
        assert_valid_condition(field: "metadata.custom_field", operator:, value: "")
      end
    ensure
      Flipper.disable(:advanced_search_metadata_operators)
    end

    test "restricts date operators for date fields" do
      record1 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "created_at", operator: "contains",
                                                                value: "x") ]) ]
      )

      assert_not record1.valid?
      condition1 = record1.groups.first.conditions.first
      assert condition1.errors.added?(:operator, :not_a_date_operator)

      record2 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "created_at", operator: "not_contains",
                                                                value: "x") ]) ]
      )

      assert_not record2.valid?
      condition2 = record2.groups.first.conditions.first
      assert condition2.errors.added?(:operator, :not_a_date_operator)

      record3 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "created_at", operator: "starts_with",
                                                                value: "x") ]) ]
      )

      assert_not record3.valid?
      condition3 = record3.groups.first.conditions.first
      assert condition3.errors.added?(:operator, :not_a_date_operator)

      record4 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "created_at", operator: "ends_with",
                                                                value: "x") ]) ]
      )

      assert_not record4.valid?
      condition4 = record4.groups.first.conditions.first
      assert condition4.errors.added?(:operator, :not_a_date_operator)

      record5 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "created_at", operator: "in",
                                                                value: [ "x" ]) ]) ]
      )

      assert_not record5.valid?
      condition5 = record5.groups.first.conditions.first
      assert condition5.errors.added?(:operator, :not_a_date_operator)

      record6 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "created_at", operator: "not_in",
                                                                value: [ "x" ]) ]) ]
      )

      assert_not record6.valid?
      condition6 = record6.groups.first.conditions.first
      assert condition6.errors.added?(:operator, :not_a_date_operator)
    end

    test "validates date format for date fields" do
      record = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "created_at", operator: "=",
                                                                value: "2024-13-40") ]) ]
      )

      assert_not record.valid?
      condition = record.groups.first.conditions.first
      assert condition.errors.added?(:value, :not_a_date)

      record1 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "created_at", operator: "=",
                                                                value: "a") ]) ]
      )

      assert_not record1.valid?
      condition1 = record1.groups.first.conditions.first
      assert condition1.errors.added?(:value, :not_a_date)

      record2 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "created_at", operator: "=",
                                                                value: "2024-12-17") ]) ]
      )

      assert record2.valid?

      Flipper.enable(:advanced_search_metadata_operators)

      record3 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "created_at", operator: "=",
                                                                value: "2024-13-40") ]) ]
      )

      assert_not record3.valid?
      condition3 = record3.groups.first.conditions.first
      assert condition3.errors.added?(:value, :not_a_date)

      record4 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "created_at", operator: "=",
                                                                value: "a") ]) ]
      )

      assert_not record4.valid?
      condition4 = record4.groups.first.conditions.first
      assert condition4.errors.added?(:value, :not_a_date)

      record5 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "created_at", operator: "=",
                                                                value: "2024-12-17") ]) ]
      )

      assert record5.valid?
    ensure
      Flipper.disable(:advanced_search_metadata_operators)
    end

    test "treats *_date fields as date fields" do
      record = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "metadata.custom_date", operator: "contains",
                                                                value: "x") ]) ]
      )

      assert_not record.valid?
      condition = record.groups.first.conditions.first
      assert condition.errors.added?(:operator, :not_a_date_operator)

      record2 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "metadata.custom_date", operator: "=",
                                                                value: "2024-99-99") ]) ]
      )

      assert_not record2.valid?
      condition2 = record2.groups.first.conditions.first
      assert condition2.errors.added?(:value, :not_a_date)

      record3 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "metadata.custom_date", operator: "=",
                                                                value: "2024-12-17") ]) ]
      )

      assert record3.valid?
    end

    test "validates numeric values for comparison operators" do
      record = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "metadata.count", operator: ">=",
                                                                value: "nope") ]) ]
      )

      assert_not record.valid?
      condition = record.groups.first.conditions.first
      assert condition.errors.added?(:value, :not_a_number)
    end

    test "enforces unique field conditions except for a valid combinable pair" do
      record = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [
                                  DummyCondition.new(field: "name", operator: "=", value: "a"),
                                  DummyCondition.new(field: "name", operator: "!=", value: "b")
                                ]) ]
      )

      assert_not record.valid?
      second = record.groups.first.conditions.last
      assert second.errors.added?(:field, :taken)

      record2 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [
                                  DummyCondition.new(field: "created_at", operator: ">=", value: "2024-01-01"),
                                  DummyCondition.new(field: "created_at", operator: "<=", value: "2024-12-31")
                                ]) ]
      )

      assert record2.valid?

      record3 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [
                                  DummyCondition.new(field: "created_at", operator: ">=", value: "2024-01-01"),
                                  DummyCondition.new(field: "created_at", operator: "<=", value: "2024-12-31"),
                                  DummyCondition.new(field: "created_at", operator: "=", value: "2024-06-01")
                                ]) ]
      )

      assert_not record3.valid?
      third = record3.groups.first.conditions.last
      assert third.errors.added?(:field, :taken)
    end

    test "validates numeric values for metadata numeric operators" do
      Flipper.enable(:advanced_search_metadata_operators)
      record = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "metadata.count", operator: "numeric_equals",
                                                                value: "not_a_number") ]) ]
      )

      assert_not record.valid?
      condition = record.groups.first.conditions.first
      assert condition.errors.added?(:value, :not_a_number)
    ensure
      Flipper.disable(:advanced_search_metadata_operators)
    end

    test "validates date values for metadata date operators" do
      Flipper.enable(:advanced_search_metadata_operators)
      record = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "metadata.count", operator: "date_not_equals",
                                                                value: "not_a_date") ]) ]
      )

      assert_not record.valid?
      condition = record.groups.first.conditions.first
      assert condition.errors.added?(:value, :not_a_date)
    ensure
      Flipper.disable(:advanced_search_metadata_operators)
    end

    test "validates metadata gteq and lteq operators" do
      Flipper.enable(:advanced_search_metadata_operators)

      record1 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [
                                  DummyCondition.new(field: "metadata.date_of_birth", operator: "date_less_than_equals",
                                                     value: "2024-01-01"),
                                  DummyCondition.new(field: "metadata.date_of_birth",
                                                     operator: "date_greater_than_equals", value: "2024-12-31")
                                ]) ]
      )

      assert record1.valid?

      record2 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [
                                  DummyCondition.new(field: "metadata.age", operator: "numeric_less_than_equals",
                                                     value: "1"),
                                  DummyCondition.new(field: "metadata.age", operator: "numeric_greater_than_equals",
                                                     value: "100")
                                ]) ]
      )

      assert record2.valid?

      record3 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [
                                  DummyCondition.new(field: "metadata.age", operator: "numeric_less_than_equals",
                                                     value: "1"),
                                  DummyCondition.new(field: "metadata.age", operator: "numeric_greater_than_equals",
                                                     value: "100"),
                                  DummyCondition.new(field: "metadata.age", operator: "numeric_equals",
                                                     value: "59")
                                ]) ]
      )

      assert_not record3.valid?
      third = record3.groups.first.conditions.last
      assert third.errors.added?(:field, :taken)

      record4 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [
                                  DummyCondition.new(field: "metadata.age", operator: "numeric_less_than_equals",
                                                     value: "1"),
                                  DummyCondition.new(field: "metadata.age", operator: "date_greater_than_equals",
                                                     value: "2026-01-01")
                                ]) ]
      )

      assert_not record4.valid?
      fourth = record4.groups.first.conditions.last
      assert fourth.errors.added?(:field, :taken)
    ensure
      Flipper.disable(:advanced_search_metadata_operators)
    end

    test "operators with advanced_search_disable_standard_operators_for_metadata_in_graphql feature flag enabled" do
      Flipper.enable(:advanced_search_metadata_operators)

      # standard operators still work on metadata field
      record1 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "metadata.test_field", operator: "=",
                                                                value: "x") ]) ]
      )

      assert record1.valid?
      assert_not record1.errors.added?(:base, :invalid)

      # metadata operator works as expected on metadata field
      record2 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "metadata.test_field", operator: "TEXT_EQUALS",
                                                                value: "x") ]) ]
      )

      assert record2.valid?
      assert_not record2.errors.added?(:base, :invalid)

      # metadata operator cannot be used on standard field
      record3 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "name", operator: "TEXT_EQUALS",
                                                                value: "x") ]) ]
      )

      assert_not record3.valid?
      assert record3.errors.added?(:base, :invalid)
      third = record3.groups.first.conditions.last
      assert third.errors.added?(:operator, :use_non_metadata_operator)

      Flipper.enable(:advanced_search_disable_standard_operators_for_metadata_in_graphql)
      # standard operators cannot be used on metadata field with
      # advanced_search_disable_standard_operators_for_metadata_in_graphql enabled
      record4 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "metadata.test_field", operator: "=",
                                                                value: "x") ]) ]
      )

      assert_not record4.valid?
      assert record4.errors.added?(:base, :invalid)
      fourth = record4.groups.first.conditions.last
      assert fourth.errors.added?(:operator, :use_metadata_operator)

      # metadata operator works as expected on metadata field with
      # advanced_search_disable_standard_operators_for_metadata_in_graphql enabled
      record5 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "metadata.test_field", operator: "TEXT_EQUALS",
                                                                value: "x") ]) ]
      )

      assert record5.valid?
      assert_not record5.errors.added?(:base, :invalid)

      # metadata operator still cannot be used on standard field with
      # advanced_search_disable_standard_operators_for_metadata_in_graphql enabled
      record6 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "name", operator: "TEXT_EQUALS",
                                                                value: "x") ]) ]
      )

      assert_not record6.valid?
      assert record6.errors.added?(:base, :invalid)
      sixth = record6.groups.first.conditions.last
      assert sixth.errors.added?(:operator, :use_non_metadata_operator)
    ensure
      Flipper.disable(:advanced_search_metadata_operators)
      Flipper.disable(:advanced_search_disable_standard_operators_for_metadata_in_graphql)
    end

    test "standard operators work as expected with advanced_search_disable_standard_operators_for_metadata_in_graphql enabled but not advanced_search_metadata_operators" do # rubocop:disable Layout/LineLength
      Flipper.enable(:advanced_search_disable_standard_operators_for_metadata_in_graphql)
      # standard operators works on metadata
      record1 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "metadata.test_field", operator: "=",
                                                                value: "x") ]) ]
      )

      assert record1.valid?
      assert_not record1.errors.added?(:base, :invalid)

      # standard operators works on standard field
      record2 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "name", operator: "=",
                                                                value: "x") ]) ]
      )

      assert record2.valid?
      assert_not record2.errors.added?(:base, :invalid)
    ensure
      Flipper.disable(:advanced_search_disable_standard_operators_for_metadata_in_graphql)
    end

    test "invalid between queries" do
      Flipper.enable(:advanced_search_metadata_operators)
      # non-date value for date operator and attaching error to start_value
      record1 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "metadata.test_field", operator: "date_between",
                                                                value: %w[a 2026-01-01]) ]) ]
      )

      assert_not record1.valid?
      condition1 = record1.groups.first.conditions.first
      assert condition1.errors.added?(:start_value, :not_a_date)

      # non-numeric value for numeric operator and attaching error to end_value
      record2 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "metadata.test_field",
                                                                operator: "numeric_between",
                                                                value: %w[1 a]) ]) ]
      )

      assert_not record2.valid?
      condition2 = record2.groups.first.conditions.first
      assert condition2.errors.added?(:end_value, :not_a_number)

      # not an array error
      record3 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "name",
                                                                operator: "between",
                                                                value: "a") ]) ]
      )

      assert_not record3.valid?
      condition3 = record3.groups.first.conditions.first
      assert condition3.errors.added?(:value, :invalid_between_value)

      # not two value array error
      record4 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "name",
                                                                operator: "between",
                                                                value: [ "a" ]) ]) ]
      )

      assert_not record4.valid?
      condition4 = record4.groups.first.conditions.first
      assert condition4.errors.added?(:value, :invalid_between_value)

      # blank values
      record5 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "name",
                                                                operator: "between",
                                                                value: [ "", "  " ]) ]) ]
      )

      assert_not record5.valid?
      condition5 = record5.groups.first.conditions.first
      assert condition5.errors.added?(:start_value, :blank)
      assert condition5.errors.added?(:end_value, :blank)

      record6 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "name",
                                                                operator: "between",
                                                                value: %w[b a]) ]) ]
      )

      assert_not record6.valid?
      condition6 = record6.groups.first.conditions.first
      assert condition6.errors.added?(:start_value, :greater_than_to)
      assert condition6.errors.added?(:end_value, :lower_than_from)

      record7 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "name",
                                                                operator: "between",
                                                                value: %w[1.1 1]) ]) ]
      )

      assert_not record7.valid?
      condition7 = record7.groups.first.conditions.first
      assert condition7.errors.added?(:start_value, :greater_than_to)
      assert condition7.errors.added?(:end_value, :lower_than_from)

      record8 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "created_at",
                                                                operator: "between",
                                                                value: %w[2020-01-02 2020-01-01]) ]) ]
      )

      assert_not record8.valid?
      condition8 = record8.groups.first.conditions.first
      assert condition8.errors.added?(:start_value, :greater_than_to)
      assert condition8.errors.added?(:end_value, :lower_than_from)

      record9 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "metadata.test_field",
                                                                operator: "numeric_between",
                                                                value: %w[100.1 100]) ]) ]
      )

      assert_not record9.valid?
      condition9 = record9.groups.first.conditions.first
      assert condition9.errors.added?(:start_value, :greater_than_to)
      assert condition9.errors.added?(:end_value, :lower_than_from)

      record10 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "metadata.test_field",
                                                                operator: "date_between",
                                                                value: %w[2024-01-02 2024-01-01]) ]) ]
      )

      assert_not record10.valid?
      condition10 = record10.groups.first.conditions.first
      assert condition10.errors.added?(:start_value, :greater_than_to)
      assert condition10.errors.added?(:end_value, :lower_than_from)

      record11 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "metadata.test_field",
                                                                operator: "date_between",
                                                                value: [ "abc", "" ]) ]) ]
      )

      assert_not record11.valid?
      condition11 = record11.groups.first.conditions.first
      assert condition11.errors.added?(:start_value, :not_a_date)
      assert condition11.errors.added?(:end_value, :blank)

      record12 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "metadata.test_field",
                                                                operator: "numeric_between",
                                                                value: [ "", "2020-01-01" ]) ]) ]
      )

      assert_not record12.valid?
      condition12 = record12.groups.first.conditions.first
      assert condition12.errors.added?(:start_value, :blank)
      assert condition12.errors.added?(:end_value, :not_a_number)
    ensure
      Flipper.disable(:advanced_search_metadata_operators)
    end

    test "between operators with different cases" do
      Flipper.enable(:advanced_search_metadata_operators)
      # Z comes before a unless .downcased
      record1 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "metadata.test_field", operator: "between",
                                                                value: %w[a Z]) ]) ]
      )

      assert record1.valid?

      record2 = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field: "metadata.test_field",
                                                                operator: "text_between",
                                                                value: %w[a Z]) ]) ]
      )

      assert record2.valid?
    ensure
      Flipper.disable(:advanced_search_metadata_operators)
    end

    private

    def assert_valid_condition(field:, operator:, value:)
      record = DummyRecord.new(
        groups: [ DummyGroup.new(conditions: [ DummyCondition.new(field:, operator:, value:) ]) ]
      )

      error_message = "Expected #{field} with #{operator} to be valid, but got: " \
                      "#{record.errors.full_messages.join(', ')} / " \
                      "#{record.groups.first.conditions.first.errors.full_messages.join(', ')}"
      assert record.valid?, error_message
    end
  end
end

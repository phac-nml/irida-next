# frozen_string_literal: true

require "test_helper"

module Irida
  module Querying
    class OperatorsTest < ActiveSupport::TestCase
      setup do
        @table = Arel::Table.new(:widgets)
        @node = @table[:name]
      end

      def field(type: :string, enum: false)
        Field.new(name: "name", type:, association: nil, column: "name",
                  normalize: nil, json_key: type == :json ? "name" : nil, enum:)
      end

      test "allowed? restricts operators by field type" do
        assert Operators.allowed?(:string, "contains")
        assert_not Operators.allowed?(:date, "contains")
        assert Operators.allowed?(:numeric, "in")
        assert_not Operators.allowed?(:date, "in")
        assert Operators.allowed?(:json, "text_equals")
        assert_not Operators.allowed?(:json, "=")
      end

      test "allowed? falls back to string operators for an unregistered type" do
        assert Operators.allowed?(:something_unregistered, "contains")
      end

      test "build raises UnknownOperatorError for an unregistered operator" do
        assert_raises Operators::UnknownOperatorError do
          Operators.build("nope", field: field, node: @node, value: "x")
        end
      end

      test "= is an exact match for standard string fields" do
        sql = Operators.build("=", field: field, node: @node, value: "widget").to_sql

        assert_includes sql, '"widgets"."name" = '
        assert_not_includes sql, "ILIKE"
      end

      test "= matches the whole day for standard date fields" do
        node = @table[:created_at]
        sql = Operators.build("=", field: field(type: :date), node: node, value: "2024-03-05").to_sql

        assert_includes sql, '"widgets"."created_at" >= '
        assert_includes sql, '"widgets"."created_at" < '
        assert_includes sql, "2024-03-05 00:00:00"
        assert_includes sql, "2024-03-06 00:00:00"
      end

      test "= raises InvalidValueError for a non-ISO8601 date value" do
        assert_raises Operators::InvalidValueError do
          Operators.build("=", field: field(type: :date), node: @table[:created_at], value: "not-a-date")
        end
      end

      test "!= excludes the whole day for standard date fields" do
        node = @table[:created_at]
        sql = Operators.build("!=", field: field(type: :date), node: node, value: "2024-03-05").to_sql

        assert_includes sql, '"widgets"."created_at" < '
        assert_includes sql, '"widgets"."created_at" >= '
      end

      test "<= is inclusive of the whole end day for date fields" do
        node = @table[:created_at]
        sql = Operators.build("<=", field: field(type: :date), node: node, value: "2024-03-05").to_sql

        assert_includes sql, '"widgets"."created_at" < '
        assert_includes sql, "2024-03-06 00:00:00"
      end

      test ">= uses the start of day for date fields" do
        node = @table[:created_at]
        sql = Operators.build(">=", field: field(type: :date), node: node, value: "2024-03-05").to_sql

        assert_includes sql, '"widgets"."created_at" >= '
        assert_includes sql, "2024-03-05 00:00:00"
      end

      test "contains/not_contains/starts_with/ends_with build ILIKE predicates" do
        assert_includes Operators.build("contains", field: field, node: @node, value: "wid").to_sql, "ILIKE '%wid%'"
        assert_includes Operators.build("starts_with", field: field, node: @node, value: "wid").to_sql,
                        "ILIKE 'wid%'"
        assert_includes Operators.build("ends_with", field: field, node: @node, value: "get").to_sql,
                        "ILIKE '%get'"
        sql = Operators.build("not_contains", field: field, node: @node, value: "wid").to_sql
        assert_includes sql, "NOT ILIKE"
        assert_includes sql, "IS NULL"
      end

      test "contains escapes LIKE metacharacters in the value" do
        sql = Operators.build("contains", field: field, node: @node, value: "50%_off\\").to_sql

        assert_includes sql, "50\\%\\_off\\\\"
      end

      test "exists/not_exists check for a present value" do
        assert_includes Operators.build("exists", field: field, node: @node, value: nil).to_sql, "IS NOT NULL"
        assert_includes Operators.build("not_exists", field: field, node: @node, value: nil).to_sql, "IS NULL"
      end

      test "in/not_in build set membership predicates" do
        assert_includes Operators.build("in", field: field, node: @node, value: %w[a b]).to_sql, "IN ('a', 'b')"
        assert_includes Operators.build("not_in", field: field, node: @node, value: %w[a b]).to_sql,
                        "NOT IN ('a', 'b')"
      end

      test "in with an empty list matches nothing; not_in with an empty list matches everything" do
        assert_equal "1=0", Operators.build("in", field: field, node: @node, value: []).to_sql
        assert_equal "1=1", Operators.build("not_in", field: field, node: @node, value: []).to_sql
      end

      test "between on a numeric field casts both bounds" do
        sql = Operators.build("between", field: field(type: :numeric), node: @node, value: [ 1, 5 ]).to_sql

        assert_includes sql, "CAST"
        assert_includes sql, "DOUBLE PRECISION"
        assert_includes sql, "BETWEEN 1.0 AND 5.0"
      end

      test "between on a date field uses DATE()" do
        sql = Operators.build("between", field: field(type: :date), node: @node,
                                         value: [ "2024-01-01", "2024-01-31" ]).to_sql

        assert_includes sql, "DATE("
        assert_includes sql, "BETWEEN '2024-01-01' AND '2024-01-31'"
      end

      test "between on a string field is a pattern-style, case-insensitive between" do
        sql = Operators.build("between", field: field, node: @node, value: %w[a z]).to_sql

        assert_includes sql, "LOWER"
        assert_includes sql, "BETWEEN 'a' AND 'z'"
      end

      test "between raises InvalidValueError for a value that isn't a two-element array" do
        assert_raises Operators::InvalidValueError do
          Operators.build("between", field: field(type: :numeric), node: @node, value: [ 1 ])
        end
      end

      test "between raises InvalidValueError for a non-numeric bound on a numeric field" do
        assert_raises Operators::InvalidValueError do
          Operators.build("between", field: field(type: :numeric), node: @node, value: [ "abc", 5 ])
        end
      end

      test "between raises InvalidValueError for a non-ISO8601 bound on a date field" do
        assert_raises Operators::InvalidValueError do
          Operators.build("between", field: field(type: :date), node: @node, value: [ "2024-01-01", "nope" ])
        end
      end

      test "text_equals pattern-matches by default and exact-matches enum fields" do
        pattern_sql = Operators.build("text_equals", field: field(type: :json), node: @node, value: "x").to_sql
        assert_includes pattern_sql, "ILIKE"

        enum_sql = Operators.build("text_equals", field: field(type: :json, enum: true), node: @node,
                                                   value: "X").to_sql
        assert_includes enum_sql, "LOWER"
        assert_not_includes enum_sql, "ILIKE"
      end

      test "text_not_equals includes NULL values for both pattern and enum fields" do
        pattern_sql = Operators.build("text_not_equals", field: field(type: :json), node: @node, value: "x").to_sql
        assert_includes pattern_sql, "IS NULL"
        assert_includes pattern_sql, "NOT ILIKE"

        enum_sql = Operators.build("text_not_equals", field: field(type: :json, enum: true), node: @node,
                                                       value: "X").to_sql
        assert_includes enum_sql, "IS NULL"
        assert_includes enum_sql, "LOWER"
      end

      test "text_contains/text_not_contains/text_starts_with/text_ends_with build ILIKE predicates" do
        assert_includes Operators.build("text_contains", field: field(type: :json), node: @node,
                                                           value: "wid").to_sql, "ILIKE '%wid%'"
        assert_includes Operators.build("text_starts_with", field: field(type: :json), node: @node,
                                                              value: "wid").to_sql, "ILIKE 'wid%'"
        assert_includes Operators.build("text_ends_with", field: field(type: :json), node: @node,
                                                            value: "get").to_sql, "ILIKE '%get'"
        sql = Operators.build("text_not_contains", field: field(type: :json), node: @node, value: "wid").to_sql
        assert_includes sql, "NOT ILIKE"
        assert_includes sql, "IS NULL"
      end

      test "text_in/text_not_in are case-insensitive set membership" do
        sql = Operators.build("text_in", field: field(type: :json), node: @node, value: %w[A B]).to_sql
        assert_includes sql, "LOWER"
        assert_includes sql, "IN ('a', 'b')"

        not_in_sql = Operators.build("text_not_in", field: field(type: :json), node: @node, value: %w[A B]).to_sql
        assert_includes not_in_sql, "IS NULL"
        assert_includes not_in_sql, "LOWER"
      end

      test "text_in with an empty list matches nothing; text_not_in with an empty list matches everything" do
        in_sql = Operators.build("text_in", field: field(type: :json), node: @node, value: []).to_sql
        not_in_sql = Operators.build("text_not_in", field: field(type: :json), node: @node, value: []).to_sql

        assert_equal "1=0", in_sql
        assert_match(/IS NULL OR 1=1/, not_in_sql)
      end

      test "text_between is a pattern-style, case-insensitive between" do
        sql = Operators.build("text_between", field: field(type: :json), node: @node, value: %w[a z]).to_sql

        assert_includes sql, "LOWER"
        assert_includes sql, "BETWEEN 'a' AND 'z'"
      end

      test "numeric_equals guards the raw value with a regex before casting" do
        sql = Operators.build("numeric_equals", field: field(type: :json), node: @node, value: 5).to_sql

        assert_includes sql, "~"
        assert_includes sql, "CAST"
        assert_includes sql, "DOUBLE PRECISION"
      end

      test "numeric_equals raises InvalidValueError for a non-numeric comparison value" do
        assert_raises Operators::InvalidValueError do
          Operators.build("numeric_equals", field: field(type: :json), node: @node, value: "abc")
        end
      end

      test "numeric_not_equals also matches values that fail the numeric regex" do
        sql = Operators.build("numeric_not_equals", field: field(type: :json), node: @node, value: 5).to_sql

        assert_includes sql, "IS NULL"
        assert_includes sql, "!~"
      end

      test "numeric_less_than_equals/numeric_greater_than_equals guard the value with the numeric regex" do
        lteq_sql = Operators.build("numeric_less_than_equals", field: field(type: :json), node: @node,
                                                                 value: 5).to_sql
        assert_includes lteq_sql, "~"
        assert_includes lteq_sql, "<="

        gteq_sql = Operators.build("numeric_greater_than_equals", field: field(type: :json), node: @node,
                                                                    value: 5).to_sql
        assert_includes gteq_sql, "~"
        assert_includes gteq_sql, ">="
      end

      test "numeric_between guards both bounds with the numeric regex" do
        sql = Operators.build("numeric_between", field: field(type: :json), node: @node, value: [ 1, 5 ]).to_sql

        assert_includes sql, "~"
        assert_includes sql, "BETWEEN 1.0 AND 5.0"
      end

      test "numeric_between raises InvalidValueError for a non-numeric bound" do
        assert_raises Operators::InvalidValueError do
          Operators.build("numeric_between", field: field(type: :json), node: @node, value: [ 1, "abc" ])
        end
      end

      test "date_equals guards the raw value with a regex before casting to a date" do
        sql = Operators.build("date_equals", field: field(type: :json), node: @node, value: "2024-01-01").to_sql

        assert_includes sql, "~"
        assert_includes sql, "TO_DATE"
      end

      test "date_equals raises InvalidValueError for a non-ISO8601 comparison value" do
        assert_raises Operators::InvalidValueError do
          Operators.build("date_equals", field: field(type: :json), node: @node, value: "not-a-date")
        end
      end

      test "date_not_equals also matches values that fail the date regex" do
        sql = Operators.build("date_not_equals", field: field(type: :json), node: @node, value: "2024-01-01").to_sql

        assert_includes sql, "IS NULL"
        assert_includes sql, "!~"
      end

      test "date_less_than_equals/date_greater_than_equals guard the value with the date regex" do
        lteq_sql = Operators.build("date_less_than_equals", field: field(type: :json), node: @node,
                                                              value: "2024-01-01").to_sql
        assert_includes lteq_sql, "~"
        assert_includes lteq_sql, "TO_DATE"
        assert_includes lteq_sql, "<="

        gteq_sql = Operators.build("date_greater_than_equals", field: field(type: :json), node: @node,
                                                                 value: "2024-01-01").to_sql
        assert_includes gteq_sql, "~"
        assert_includes gteq_sql, "TO_DATE"
        assert_includes gteq_sql, ">="
      end

      test "date_between guards both bounds with the date regex" do
        sql = Operators.build("date_between", field: field(type: :json), node: @node,
                                               value: [ "2024-01-01", "2024-01-31" ]).to_sql

        assert_includes sql, "~"
        assert_includes sql, "BETWEEN '2024-01-01' AND '2024-01-31'"
      end

      test "date_between raises InvalidValueError for a non-ISO8601 bound" do
        assert_raises Operators::InvalidValueError do
          Operators.build("date_between", field: field(type: :json), node: @node,
                                           value: [ "2024-01-01", "nope" ])
        end
      end

      test "numeric_exists/numeric_not_exists check the regex without casting" do
        assert_includes Operators.build("numeric_exists", field: field(type: :json), node: @node, value: nil).to_sql,
                        "~"
        sql = Operators.build("numeric_not_exists", field: field(type: :json), node: @node, value: nil).to_sql
        assert_includes sql, "IS NULL"
        assert_includes sql, "!~"
      end

      test "date_exists/date_not_exists check the regex without casting" do
        assert_includes Operators.build("date_exists", field: field(type: :json), node: @node, value: nil).to_sql,
                        "~"
        sql = Operators.build("date_not_exists", field: field(type: :json), node: @node, value: nil).to_sql
        assert_includes sql, "IS NULL"
        assert_includes sql, "!~"
      end
    end
  end
end

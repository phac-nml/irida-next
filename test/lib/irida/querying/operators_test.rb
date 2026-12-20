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

      # Runs `predicate` against an inline `widgets(name)` table holding
      # `values` and returns the ones that match.
      def matching(predicate, values)
        connection = ActiveRecord::Base.connection
        rows = values.map { |value| "(#{connection.quote(value)})" }.join(", ")
        connection.select_values("SELECT name FROM (VALUES #{rows}) AS widgets(name) WHERE #{predicate.to_sql}")
      end

      test "allowed? restricts operators by field type" do
        assert Operators.allowed?(:string, "contains")
        assert_not Operators.allowed?(:date, "contains")
        assert Operators.allowed?(:numeric, "in")
        assert_not Operators.allowed?(:date, "in")
        assert Operators.allowed?(:json, "text_eq")
        assert_not Operators.allowed?(:json, "eq")
      end

      test "allowed? falls back to string operators for an unregistered type" do
        assert Operators.allowed?(:something_unregistered, "contains")
      end

      test "build raises UnknownOperatorError for an unregistered operator" do
        assert_raises Operators::UnknownOperatorError do
          Operators.build("nope", field: field, node: @node, value: "x")
        end
      end

      test "eq is an exact match for standard string fields" do
        sql = Operators.build("eq", field: field, node: @node, value: "widget").to_sql

        assert_includes sql, '"widgets"."name" = '
        assert_not_includes sql, "ILIKE"
      end

      test "not_eq is an exact mismatch for standard string fields" do
        sql = Operators.build("not_eq", field: field, node: @node, value: "widget").to_sql

        assert_includes sql, '"widgets"."name" != '
      end

      test "lteq/gteq compare standard numeric fields directly" do
        node = @table[:count]

        assert_includes Operators.build("lteq", field: field(type: :numeric), node:, value: 5).to_sql,
                        '"widgets"."count" <= 5'
        assert_includes Operators.build("gteq", field: field(type: :numeric), node:, value: 5).to_sql,
                        '"widgets"."count" >= 5'
      end

      test "eq matches the whole day for standard date fields" do
        node = @table[:created_at]
        sql = Operators.build("eq", field: field(type: :date), node: node, value: "2024-03-05").to_sql

        assert_includes sql, '"widgets"."created_at" >= '
        assert_includes sql, '"widgets"."created_at" < '
        assert_includes sql, "2024-03-05 00:00:00"
        assert_includes sql, "2024-03-06 00:00:00"
      end

      test "date values must be real YYYY-MM-DD dates" do
        [ "not-a-date", "2024-W10-2", "2024-065", "2024-02-30" ].each do |value|
          assert_raises Operators::InvalidValueError, value do
            Operators.build("eq", field: field(type: :date), node: @table[:created_at], value:)
          end
        end
      end

      test "not_eq excludes the whole day for standard date fields" do
        node = @table[:created_at]
        sql = Operators.build("not_eq", field: field(type: :date), node: node, value: "2024-03-05").to_sql

        assert_includes sql, '"widgets"."created_at" < \'2024-03-05 00:00:00'
        assert_includes sql, '"widgets"."created_at" >= \'2024-03-06 00:00:00'
      end

      test "lteq is inclusive of the whole end day for date fields" do
        node = @table[:created_at]
        sql = Operators.build("lteq", field: field(type: :date), node: node, value: "2024-03-05").to_sql

        assert_includes sql, '"widgets"."created_at" < '
        assert_includes sql, "2024-03-06 00:00:00"
      end

      test "gteq uses the start of day for date fields" do
        node = @table[:created_at]
        sql = Operators.build("gteq", field: field(type: :date), node: node, value: "2024-03-05").to_sql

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

      test "pattern operators escape LIKE metacharacters in the value" do
        %w[starts_with ends_with text_contains text_not_contains text_starts_with text_ends_with].each do |name|
          type = name.start_with?("text_") ? :json : :string
          sql = Operators.build(name, field: field(type:), node: @node, value: "5%_off").to_sql

          assert_includes sql, "5\\%\\_off", name
        end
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

      test "list operators raise InvalidValueError for a non-scalar entry or too many values" do
        %w[in not_in text_in text_not_in].each do |name|
          assert_raises Operators::InvalidValueError, name do
            Operators.build(name, field: field(type: :json), node: @node, value: { "0" => "a" })
          end

          assert_raises Operators::InvalidValueError, name do
            Operators.build(name, field: field(type: :json), node: @node,
                                  value: Array.new(Operators::MAX_LIST_SIZE + 1, "a"))
          end
        end
      end

      test "scalar operators raise InvalidValueError for an array or hash value" do
        assert_raises(Operators::InvalidValueError) { Operators.build("eq", field:, node: @node, value: %w[a b]) }
        assert_raises Operators::InvalidValueError do
          Operators.build("text_eq", field: field(type: :json), node: @node, value: { "a" => 1 })
        end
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

      test "between raises InvalidValueError for a value that isn't a two-element array of scalars" do
        [ [ 1 ], "1..5", { "0" => 1, "1" => 5 }, [ [ 1 ], 5 ] ].each do |value|
          assert_raises Operators::InvalidValueError, value.inspect do
            Operators.build("between", field: field(type: :numeric), node: @node, value:)
          end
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

      test "text_eq pattern-matches by default and exact-matches enum fields" do
        pattern_sql = Operators.build("text_eq", field: field(type: :json), node: @node, value: "x").to_sql
        assert_includes pattern_sql, "ILIKE"

        enum_sql = Operators.build("text_eq", field: field(type: :json, enum: true), node: @node,
                                                   value: "X").to_sql
        assert_includes enum_sql, "LOWER"
        assert_not_includes enum_sql, "ILIKE"
      end

      test "text_eq/text_not_eq raise InvalidValueError for a pattern ending in an unescaped backslash" do
        %w[text_eq text_not_eq].each do |name|
          assert_raises Operators::InvalidValueError, name do
            Operators.build(name, field: field(type: :json), node: @node, value: "foo\\")
          end
        end

        predicate = Operators.build("text_eq", field: field(type: :json), node: @node, value: "foo\\\\")
        assert_equal [ "foo\\" ], matching(predicate, [ "foo\\", "foo" ])
      end

      test "text_not_eq includes NULL values for both pattern and enum fields" do
        pattern_sql = Operators.build("text_not_eq", field: field(type: :json), node: @node, value: "x").to_sql
        assert_includes pattern_sql, "IS NULL"
        assert_includes pattern_sql, "NOT ILIKE"

        enum_sql = Operators.build("text_not_eq", field: field(type: :json, enum: true), node: @node,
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

      test "numeric_eq only casts the stored value inside a regex-guarded CASE" do
        sql = Operators.build("numeric_eq", field: field(type: :json), node: @node, value: 5).to_sql

        assert_match(/CASE WHEN .* ~ .* THEN CAST\(.* AS NUMERIC\) END = 5\.0/, sql)
      end

      test "JSON numeric operators treat malformed or oversized stored values as no match" do
        values = [ "5", "-2.5", "abc", "9" * 400, nil ]

        assert_equal [ "5" ], matching(Operators.build("numeric_gteq", field: field(type: :json), node: @node,
                                                                       value: "0"), values)
        assert_equal [ "-2.5" ], matching(Operators.build("numeric_lteq", field: field(type: :json), node: @node,
                                                                          value: "-1.5"), values)
        assert_equal [ "-2.5", "abc", "9" * 400, nil ],
                     matching(Operators.build("numeric_not_eq", field: field(type: :json), node: @node, value: 5),
                              values)
      end

      test "numeric_eq raises InvalidValueError for a non-numeric comparison value" do
        assert_raises Operators::InvalidValueError do
          Operators.build("numeric_eq", field: field(type: :json), node: @node, value: "abc")
        end
      end

      test "numeric_not_eq also matches values that fail the numeric regex" do
        sql = Operators.build("numeric_not_eq", field: field(type: :json), node: @node, value: 5).to_sql

        assert_includes sql, "IS NULL"
        assert_includes sql, "!~"
      end

      test "numeric_lteq/numeric_gteq guard the value with the numeric regex" do
        lteq_sql = Operators.build("numeric_lteq", field: field(type: :json), node: @node,
                                                                 value: 5).to_sql
        assert_includes lteq_sql, "~"
        assert_includes lteq_sql, "<="

        gteq_sql = Operators.build("numeric_gteq", field: field(type: :json), node: @node,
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

      test "date_eq only compares the stored value inside a regex-guarded CASE" do
        sql = Operators.build("date_eq", field: field(type: :json), node: @node, value: "2024-01-01").to_sql

        assert_match(/CASE WHEN .* ~ .* THEN LEFT\(.*\) END = '2024-01-01'/, sql)
      end

      test "date_eq raises InvalidValueError for a comparison value that isn't a YYYY-MM-DD date" do
        [ "not-a-date", "2024-W10-2", "2024-13-01" ].each do |value|
          assert_raises Operators::InvalidValueError, value do
            Operators.build("date_eq", field: field(type: :json), node: @node, value:)
          end
        end
      end

      test "JSON date operators treat impossible or malformed stored dates as no match" do
        values = [ "2024-03-05", "2024-03", "2024-13-45", "abc", nil ]

        assert_equal [ "2024-03-05", "2024-03" ],
                     matching(Operators.build("date_gteq", field: field(type: :json), node: @node,
                                                            value: "2024-03-01"), values)
        assert_equal [ "2024-03" ],
                     matching(Operators.build("date_eq", field: field(type: :json), node: @node,
                                                          value: "2024-03-01"), values)

        between = Operators.build("date_between", field: field(type: :json), node: @node,
                                                   value: [ "2024-01-01", "2024-12-31" ])
        assert_equal [ "2024-03-05" ], matching(between, values)
      end

      test "date_not_eq also matches values that fail the date regex" do
        sql = Operators.build("date_not_eq", field: field(type: :json), node: @node, value: "2024-01-01").to_sql

        assert_includes sql, "IS NULL"
        assert_includes sql, "!~"
      end

      test "date_lteq/date_gteq guard the value with the date regex" do
        lteq_sql = Operators.build("date_lteq", field: field(type: :json), node: @node,
                                                              value: "2024-01-01").to_sql
        assert_includes lteq_sql, "~"
        assert_includes lteq_sql, "<="

        gteq_sql = Operators.build("date_gteq", field: field(type: :json), node: @node,
                                                                 value: "2024-01-01").to_sql
        assert_includes gteq_sql, "~"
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

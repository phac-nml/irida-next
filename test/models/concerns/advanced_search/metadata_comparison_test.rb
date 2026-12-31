# frozen_string_literal: true

require "test_helper"

module AdvancedSearch
  class MetadataComparisonTest < ActiveSupport::TestCase
    class TestClass
      include AdvancedSearch::MetadataComparison
      include AdvancedSearch::Operators::SetOperators
    end

    def setup
      @test_instance = TestClass.new
      @scope = WorkflowExecution.all
      @node = WorkflowExecution.arel_table[:name]
    end

    # Returns the Arel predicate added by the `.where` call under test (the
    # last predicate in the relation's where clause), so tests can assert on
    # the exact AST node generated instead of on `to_sql`'s output, which
    # always substitutes bind values back in as literals for display and so
    # can't distinguish a bound query from a literal-inlined one.
    def last_predicate(result)
      result.where_clause.send(:predicates).last
    end

    # condition_date_comparison tests
    test "condition_date_comparison includes date regex validation" do
      result = @test_instance.send(:metadata_condition_date_comparison, @scope, @node, "2024-01-01", :lteq)
      sql = result.to_sql
      # Regex matches YYYY, YYYY-MM, or YYYY-MM-DD formats
      assert_includes sql, "~"
      assert_includes sql, "TO_DATE"
      assert_includes sql, "YYYY-MM-DD"
    end

    test "condition_date_comparison returns none for invalid date format" do
      result = @test_instance.send(:metadata_condition_date_comparison, @scope, @node, "2024-99-40", :lteq)
      assert result.none?
    end

    test "condition_date_comparison works with gteq" do
      result = @test_instance.send(:metadata_condition_date_comparison, @scope, @node, "2024-06-15", :gteq)
      sql = result.to_sql
      assert_includes sql, ">="
      assert_includes sql, "TO_DATE"
    end

    test "condition_date_comparison with not_eq also matches missing or non-date values" do
      result = @test_instance.send(:metadata_condition_date_comparison, @scope, @node, "2024-06-15", :not_eq)
      sql = result.to_sql
      assert_includes sql, "IS NULL"
      assert_includes sql, "!~"
      assert_includes sql, "TO_DATE"
      assert_includes sql, "!= '2024-06-15'"
    end

    # condition_numeric_comparison tests
    test "condition_numeric_comparison includes numeric regex validation" do
      result = @test_instance.send(:metadata_condition_numeric_comparison, @scope, @node, "123", :lteq)
      sql = result.to_sql
      # Regex matches integers and decimals (including negatives)
      assert_includes sql, "~"
      assert_includes sql, "CAST"
    end

    test "condition_numeric_comparison returns none for invalid numeric format" do
      result = @test_instance.send(:metadata_condition_numeric_comparison, @scope, @node, "12a3", :lteq)
      assert result.none?
    end

    test "condition_numeric_comparison works with gteq" do
      result = @test_instance.send(:metadata_condition_numeric_comparison, @scope, @node, "456.78", :gteq)
      sql = result.to_sql
      assert_includes sql, ">="
      assert_includes sql, "CAST"
      assert_includes sql, "DOUBLE PRECISION"
    end

    test "condition_numeric_comparison works with eq" do
      result = @test_instance.send(:metadata_condition_numeric_comparison, @scope, @node, "456.78", :eq)
      sql = result.to_sql
      assert_includes sql, "="
      assert_includes sql, "CAST"
      assert_includes sql, "DOUBLE PRECISION"
    end

    test "condition_numeric_comparison works with not_eq" do
      result = @test_instance.send(:metadata_condition_numeric_comparison, @scope, @node, "456.78", :not_eq)
      sql = result.to_sql
      assert_includes sql, "!="
      assert_includes sql, "CAST"
      assert_includes sql, "DOUBLE PRECISION"
    end

    test "condition_in_metadata" do
      result = @test_instance.send(:condition_in_metadata,
                                   @scope, @node, %w[Test Value])
      sql = result.to_sql
      assert_includes sql, "LOWER"
      assert_includes sql, "IN"
    end

    # SQL generation test: assert on the Arel predicate shape so that future
    # changes to how IN/NOT IN values are bound (vs. inlined as SQL literals)
    # are easy to see.
    test "condition_in_metadata binds values via BindParam" do
      result = @test_instance.send(:condition_in_metadata, @scope, @node, %w[Test Value])
      predicate = last_predicate(result)

      assert_instance_of Arel::Nodes::In, predicate
      assert_instance_of Arel::Nodes::NamedFunction, predicate.left
      assert_equal "LOWER", predicate.left.name
      assert predicate.right.all?(Arel::Nodes::BindParam)
      assert_equal %w[test value], predicate.right.map(&:value)
    end

    test "condition_not_in_metadata includes a null check and NOT IN" do
      result = @test_instance.send(:condition_not_in_metadata, @scope, @node, %w[Test Value])
      sql = result.to_sql
      assert_includes sql, "IS NULL"
      assert_includes sql, "LOWER"
      assert_includes sql, "NOT IN"
    end

    test "condition_not_in_metadata binds values via BindParam" do
      result = @test_instance.send(:condition_not_in_metadata, @scope, @node, %w[Test Value])
      grouping = last_predicate(result)
      # condition_not_in_metadata ORs a null check with the NOT IN predicate
      not_in_predicate = grouping.expr.children.find { |child| child.is_a?(Arel::Nodes::NotIn) }

      assert_instance_of Arel::Nodes::Grouping, grouping
      assert_instance_of Arel::Nodes::Or, grouping.expr
      assert_instance_of Arel::Nodes::NamedFunction, not_in_predicate.left
      assert_equal "LOWER", not_in_predicate.left.name
      assert not_in_predicate.right.all?(Arel::Nodes::BindParam)
      assert_equal %w[test value], not_in_predicate.right.map(&:value)
    end

    test "condition_metadata_exists for date" do
      result = @test_instance.send(:condition_metadata_exists, @scope, @node, :date)
      sql = result.to_sql
      assert_includes sql, "\"workflow_executions\".\"name\" ~ '^\\d{4}(-\\d{2}){0,2}$'"
    end

    test "condition_metadata_not_exists for date" do
      result = @test_instance.send(:condition_metadata_not_exists, @scope, @node, :date)
      sql = result.to_sql
      assert_includes sql, '("workflow_executions"."name" IS NULL'
      assert_includes sql, "OR \"workflow_executions\".\"name\" !~ '^\\d{4}(-\\d{2}){0,2}$')"
    end

    test "condition_metadata_exists for numeric" do
      result = @test_instance.send(:condition_metadata_exists, @scope, @node, :numeric)
      sql = result.to_sql
      assert_includes sql, "\"workflow_executions\".\"name\" ~ '^-?\\d+(\\.\\d+)?$'"
    end

    test "condition_metadata_not_exists for numeric" do
      result = @test_instance.send(:condition_metadata_not_exists, @scope, @node, :numeric)
      sql = result.to_sql
      assert_includes sql, '("workflow_executions"."name" IS NULL'
      assert_includes sql, "OR \"workflow_executions\".\"name\" !~ '^-?\\d+(\\.\\d+)?$')"
    end

    test "metadata_condition_date_between" do
      result = @test_instance.send(:metadata_condition_date_between,
                                   @scope, @node, %w[2026-01-01 2026-12-31])
      sql = result.to_sql
      assert_includes sql, "AND TO_DATE(\"workflow_executions\".\"name\", 'YYYY-MM-DD') BETWEEN '2026-01-01' AND '2026-12-31'" # rubocop:disable Layout/LineLength
    end
  end
end

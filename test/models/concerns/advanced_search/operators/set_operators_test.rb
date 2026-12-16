# frozen_string_literal: true

require "test_helper"

module AdvancedSearch
  module Operators
    class SetOperatorsTest < ActiveSupport::TestCase
      # Test class that includes the SetOperators module
      class TestClass
        include AdvancedSearch::Operators::SetOperators
        include AdvancedSearch::MetadataComparison
        include AdvancedSearch::Operators

        # Helper method from parent Operators module
        def enum_metadata_field?(field_name)
          WorkflowExecution::FieldConfiguration::ENUM_METADATA_FIELDS.include?(field_name)
        end
      end

      def setup
        @test_instance = TestClass.new
        @scope = WorkflowExecution.all
        @node = WorkflowExecution.arel_table[:name]
        @state_node = WorkflowExecution.arel_table[:state]
      end

      # Returns the Arel predicate added by the `.where` call under test (the
      # last predicate in the relation's where clause), so tests can assert on
      # the exact AST node generated instead of on `to_sql`'s output, which
      # always substitutes bind values back in as literals for display and so
      # can't distinguish a bound query from a literal-inlined one.
      def last_predicate(result)
        result.where_clause.send(:predicates).last
      end

      # downcase_values tests
      test "downcase_values downcases all string values" do
        result = @test_instance.send(:downcase_values, %w[Test VALUE Mixed])
        assert_equal %w[test value mixed], result
      end

      test "downcase_values removes nil values" do
        result = @test_instance.send(:downcase_values, [ "Test", nil, "Value" ])
        assert_equal %w[test value], result
      end

      test "downcase_values converts non-strings to downcased strings" do
        result = @test_instance.send(:downcase_values, [ 123, :Symbol ])
        assert_equal %w[123 symbol], result
      end

      test "downcase_values handles scalar values" do
        result = @test_instance.send(:downcase_values, "TeSt")
        assert_equal [ "test" ], result
      end

      # condition_in tests
      test "condition_in uses exact match IN for regular fields" do
        result = @test_instance.send(:condition_in,
                                     @scope, @state_node, %w[completed running], "state")
        sql = result.to_sql
        assert_includes sql, '"workflow_executions"."state" IN'
        assert_not_includes sql, "LOWER"
      end

      test "condition_in uses case-insensitive IN for metadata fields" do
        result = @test_instance.send(:condition_in,
                                     @scope, @node, %w[Test Value], "metadata.some_field")
        sql = result.to_sql
        assert_includes sql, "LOWER"
        assert_includes sql, "IN"
      end

      test "condition_in uses case-insensitive IN for name field" do
        result = @test_instance.send(:condition_in,
                                     @scope, @node, %w[Test Value], "name")
        sql = result.to_sql
        assert_includes sql, "LOWER"
        assert_includes sql, "IN"
      end

      test "condition_in uses case-insensitive IN for enum metadata fields" do
        result = @test_instance.send(:condition_in,
                                     @scope, @node, %w[phac-nml/pipeline1 phac-nml/pipeline2],
                                     "metadata.pipeline_id")
        sql = result.to_sql
        assert_includes sql, "IN"
        assert_includes sql, "LOWER"
      end

      test "condition_in uses case-insensitive IN for workflow_version enum field" do
        result = @test_instance.send(:condition_in,
                                     @scope, @node, %w[1.0.0 2.0.0], "metadata.workflow_version")
        sql = result.to_sql
        assert_includes sql, "IN"
        assert_includes sql, "LOWER"
      end

      test "condition_in handles scalar value for regular fields" do
        result = @test_instance.send(:condition_in,
                                     @scope, @state_node, "completed", "state")
        sql = result.to_sql
        assert_includes sql, '"workflow_executions"."state" IN'
      end

      # SQL generation tests: assert on the Arel predicate shape so that future
      # changes to how IN/NOT IN values are bound (vs. inlined as SQL literals)
      # are easy to see.
      test "condition_in binds values for regular fields via HomogeneousIn" do
        result = @test_instance.send(:condition_in,
                                     @scope, @state_node, %w[completed running], "state")
        predicate = last_predicate(result)

        assert_instance_of Arel::Nodes::HomogeneousIn, predicate
        assert_equal :in, predicate.type
        assert_equal "state", predicate.attribute.name
        assert_equal %w[completed running], predicate.values
      end

      test "condition_in binds values for name field via BindParam" do
        result = @test_instance.send(:condition_in,
                                     @scope, @node, %w[Test Value], "name")
        predicate = last_predicate(result)

        assert_instance_of Arel::Nodes::In, predicate
        assert_instance_of Arel::Nodes::NamedFunction, predicate.left
        assert_equal "LOWER", predicate.left.name
        assert predicate.right.all?(Arel::Nodes::BindParam)
        assert_equal %w[test value], predicate.right.map(&:value)
      end

      test "condition_in falls back to an empty IN for an empty value list" do
        result = @test_instance.send(:condition_in, @scope, @state_node, [], "state")

        assert_instance_of Arel::Nodes::In, last_predicate(result)
        assert_includes result.to_sql, "1=0"
      end

      # condition_not_in tests
      test "condition_not_in uses exact match NOT IN for regular fields" do
        result = @test_instance.send(:condition_not_in,
                                     @scope, @state_node, %w[completed running], "state")
        sql = result.to_sql
        assert_includes sql, '"workflow_executions"."state" NOT IN'
        assert_not_includes sql, "LOWER"
      end

      test "condition_not_in uses case-insensitive NOT IN with null check for metadata fields" do
        result = @test_instance.send(:condition_not_in,
                                     @scope, @node, %w[Test Value], "metadata.some_field")
        sql = result.to_sql
        assert_includes sql, "LOWER"
        assert_includes sql, "NOT IN"
        assert_includes sql, "IS NULL"
      end

      test "condition_not_in uses case-insensitive NOT IN for name field" do
        result = @test_instance.send(:condition_not_in,
                                     @scope, @node, %w[Test Value], "name")
        sql = result.to_sql
        assert_includes sql, "LOWER"
        assert_includes sql, "NOT IN"
      end

      test "condition_not_in uses case-insensitive NOT IN for enum metadata fields" do
        result = @test_instance.send(:condition_not_in,
                                     @scope, @node, %w[phac-nml/pipeline1 phac-nml/pipeline2], "metadata.pipeline_id")
        sql = result.to_sql
        assert_includes sql, "NOT IN"
        assert_includes sql, "LOWER"
      end

      test "condition_not_in uses case-insensitive NOT IN for workflow_version enum field" do
        result = @test_instance.send(:condition_not_in,
                                     @scope, @node, %w[1.0.0 2.0.0], "metadata.workflow_version")
        sql = result.to_sql
        assert_includes sql, "NOT IN"
        assert_includes sql, "LOWER"
      end

      test "condition_not_in handles scalar value for regular fields" do
        result = @test_instance.send(:condition_not_in,
                                     @scope, @state_node, "completed", "state")
        sql = result.to_sql
        assert_includes sql, '"workflow_executions"."state" NOT IN'
      end

      # SQL generation tests: assert on the Arel predicate shape so that future
      # changes to how IN/NOT IN values are bound (vs. inlined as SQL literals)
      # are easy to see.
      test "condition_not_in binds values for regular fields via HomogeneousIn" do
        result = @test_instance.send(:condition_not_in,
                                     @scope, @state_node, %w[completed running], "state")
        predicate = last_predicate(result)

        assert_instance_of Arel::Nodes::HomogeneousIn, predicate
        assert_equal :notin, predicate.type
        assert_equal "state", predicate.attribute.name
        assert_equal %w[completed running], predicate.values
      end

      test "condition_not_in binds values for name field via BindParam" do
        result = @test_instance.send(:condition_not_in,
                                     @scope, @node, %w[Test Value], "name")
        predicate = last_predicate(result)

        assert_instance_of Arel::Nodes::NotIn, predicate
        assert_instance_of Arel::Nodes::NamedFunction, predicate.left
        assert_equal "LOWER", predicate.left.name
        assert predicate.right.all?(Arel::Nodes::BindParam)
        assert_equal %w[test value], predicate.right.map(&:value)
      end

      test "condition_not_in falls back to an empty NOT IN (matches all) for an empty value list" do
        result = @test_instance.send(:condition_not_in, @scope, @state_node, [], "state")

        assert_instance_of Arel::Nodes::NotIn, last_predicate(result)
        assert_includes result.to_sql, "1=1"
      end
    end
  end
end

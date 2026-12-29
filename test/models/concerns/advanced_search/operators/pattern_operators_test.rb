# frozen_string_literal: true

require "test_helper"

module AdvancedSearch
  module Operators
    class PatternOperatorsTest < ActiveSupport::TestCase
      # Test class that includes the PatternOperators module
      class TestClass
        include AdvancedSearch::Operators::PatternOperators
      end

      def setup
        @test_instance = TestClass.new
        @scope = WorkflowExecution.all
        @node = WorkflowExecution.arel_table[:name]
        @uuid_node = WorkflowExecution.arel_table[:id]
      end

      # escape_like_wildcards tests
      test "escape_like_wildcards escapes percent sign" do
        assert_equal '\\%test', @test_instance.send(:escape_like_wildcards, "%test")
      end

      test "escape_like_wildcards escapes underscore" do
        assert_equal '\\_test', @test_instance.send(:escape_like_wildcards, "_test")
      end

      test "escape_like_wildcards escapes backslash" do
        assert_equal '\\\\test', @test_instance.send(:escape_like_wildcards, '\\test')
      end

      test "escape_like_wildcards escapes multiple special characters" do
        assert_equal '\\%\\_\\\\', @test_instance.send(:escape_like_wildcards, "%_\\")
      end

      test "escape_like_wildcards returns string unchanged if no special characters" do
        # NOTE: underscore IS a special character in SQL LIKE, so it gets escaped
        assert_equal "normalstring", @test_instance.send(:escape_like_wildcards, "normalstring")
      end

      # uuid_column? tests
      test "uuid_column? returns true for uuid column" do
        assert @test_instance.send(:uuid_column?, WorkflowExecution, "id")
      end

      test "uuid_column? returns false for non-uuid column" do
        assert_not @test_instance.send(:uuid_column?, WorkflowExecution, "name")
      end

      test "uuid_column? returns false for non-existent column" do
        assert_not @test_instance.send(:uuid_column?, WorkflowExecution, "nonexistent")
      end

      # cast_to_text_if_uuid tests
      test "cast_to_text_if_uuid returns original node for non-uuid column" do
        result = @test_instance.send(:cast_to_text_if_uuid, @node, WorkflowExecution, "name")
        assert_equal @node, result
      end

      test "cast_to_text_if_uuid returns cast function for uuid column" do
        result = @test_instance.send(:cast_to_text_if_uuid, @uuid_node, WorkflowExecution, "id")
        assert_instance_of Arel::Nodes::NamedFunction, result
        assert_equal "CAST", result.name
      end

      # define_search_node tests
      test "define_search_node returns the original node without a model class or field name" do
        assert_same @uuid_node, @test_instance.send(:define_search_node, nil, "id", @uuid_node)
        assert_same @uuid_node, @test_instance.send(:define_search_node, WorkflowExecution, nil, @uuid_node)
      end

      # condition_contains tests
      test "condition_contains creates ILIKE query with wildcards" do
        result = @test_instance.send(:condition_contains, @scope, @node, "test", WorkflowExecution, "id")
        sql = result.to_sql
        assert_includes sql, "ILIKE '%test%'"
      end

      test "condition_contains escapes special characters in value" do
        result = @test_instance.send(:condition_contains, @scope, @node, "%test%", WorkflowExecution, "id")
        sql = result.to_sql
        assert_includes sql, "ILIKE '%\\%test\\%%'"
      end

      test "condition_contains casts uuid column to text" do
        result = @test_instance.send(:condition_contains, @scope, @uuid_node, "abc",
                                     WorkflowExecution, "id")
        sql = result.to_sql
        assert_includes sql, "CAST"
        assert_includes sql, "TEXT"
      end

      # condition_not_contains tests
      test "condition_not_contains creates NOT ILIKE query with null check" do
        result = @test_instance.send(:condition_not_contains, @scope, @node, "test", WorkflowExecution, "id")
        sql = result.to_sql
        assert_includes sql, "NOT ILIKE"
        assert_includes sql, "IS NULL"
      end

      test "condition_not_contains escapes special characters in value" do
        result = @test_instance.send(:condition_not_contains, @scope, @node, "%test%", WorkflowExecution, "id")
        sql = result.to_sql
        assert_includes sql, "NOT ILIKE '%\\%test\\%%'"
      end

      # condition_starts_with tests
      test "condition_starts_with creates ILIKE query with leading wildcard" do
        result = @test_instance.send(:condition_starts_with, @scope, @node, "test", WorkflowExecution, "id")
        sql = result.to_sql
        assert_includes sql, "ILIKE 'test%'"
      end

      test "condition_starts_with escapes special characters in value" do
        result = @test_instance.send(:condition_starts_with, @scope, @node, "%test%", WorkflowExecution, "id")
        sql = result.to_sql
        assert_includes sql, "ILIKE '\\%test\\%%'"
      end

      test "condition_starts_with casts uuid column to text" do
        result = @test_instance.send(:condition_starts_with, @scope, @uuid_node, "abc",
                                     WorkflowExecution, "id")
        sql = result.to_sql
        assert_includes sql, "CAST"
        assert_includes sql, "TEXT"
      end

      # condition_ends_with tests
      test "condition_ends_with creates ILIKE query with trailing wildcard" do
        result = @test_instance.send(:condition_ends_with, @scope, @node, "test", WorkflowExecution, "id")
        sql = result.to_sql
        assert_includes sql, "ILIKE '%test'"
      end

      test "condition_ends_with escapes special characters in value" do
        result = @test_instance.send(:condition_ends_with, @scope, @node, "%test%", WorkflowExecution, "id")
        sql = result.to_sql
        assert_includes sql, "ILIKE '%\\%test\\%'"
      end

      test "condition_ends_with casts uuid column to text" do
        result = @test_instance.send(:condition_ends_with, @scope, @uuid_node, "abc",
                                     WorkflowExecution, "id")
        sql = result.to_sql
        assert_includes sql, "CAST"
        assert_includes sql, "TEXT"
      end
    end
  end
end

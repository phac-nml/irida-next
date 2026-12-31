# frozen_string_literal: true

require "test_helper"

module AdvancedSearch
  class QueryingTest < ActiveSupport::TestCase
    # Minimal includer that relies on the concern's defaults (`search_scope`, `group_base_scope`).
    class TestQuery
      include ActiveModel::Model
      include ActiveModel::Attributes
      include AdvancedSearch::Querying

      attribute :column, :string
      attribute :direction, :string

      def model_class
        Sample
      end
    end

    setup do
      @scope = Sample.where(project_id: projects(:project1).id)
    end

    test "search_scope defaults to the model class" do
      assert_equal Sample, TestQuery.new.send(:search_scope)
    end

    test "apply_sort leaves the scope unsorted without a column or direction" do
      assert_same @scope, TestQuery.new(column: nil, direction: "asc").send(:apply_sort, @scope)
      assert_same @scope, TestQuery.new(column: "name", direction: "").send(:apply_sort, @scope)
    end

    test "apply_sort adds an id tie-breaker unless sorting by id" do
      by_name = TestQuery.new(column: "name", direction: "asc").send(:apply_sort, @scope)
      assert_equal %w[name id], by_name.order_values.map { |order| order.expr.name }

      by_id = TestQuery.new(column: "id", direction: "desc").send(:apply_sort, @scope)
      assert_equal 1, by_id.order_values.size
      assert_equal "id", by_id.order_values.sole.expr.name
      assert_equal :desc, by_id.order_values.sole.direction
    end

    test "apply_sort orders metadata columns using the model's metadata sort" do
      sorted = TestQuery.new(column: "metadata.metadatafield1", direction: "asc").send(:apply_sort, @scope)

      assert_includes sorted.to_sql, %(ORDER BY "samples"."metadata" ->> 'metadatafield1' collate numeric ASC)
    end
  end
end

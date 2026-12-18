# frozen_string_literal: true

require "test_helper"

module Irida
  module Querying
    class QueryTest < ActiveSupport::TestCase
      # A dummy model/scope is enough here: malformed params are rejected by
      # `Tree.parse` inside `Query#initialize`, before any model/Arel
      # interaction happens, so these tests don't need a real (or fake)
      # ActiveRecord-backed model.
      setup do
        @model = Object.new
        @scope = Object.new
      end

      test "raises Tree::InvalidNodeError when a node mixes a group and a condition" do
        assert_raises Tree::InvalidNodeError do
          Query.new(model: @model, params: { field: "puid", operator: "=", value: "x", conditions: [] },
                    scope: @scope)
        end
      end

      test "raises Tree::InvalidNodeError for an unknown combinator" do
        assert_raises Tree::InvalidNodeError do
          Query.new(model: @model, params: { combinator: :xor, conditions: [] }, scope: @scope)
        end
      end

      test "raises Tree::InvalidNodeError when not does not have exactly one condition" do
        assert_raises Tree::InvalidNodeError do
          Query.new(model: @model, params: { combinator: :not, conditions: [] }, scope: @scope)
        end

        assert_raises Tree::InvalidNodeError do
          Query.new(model: @model, params: {
                      combinator: :not,
                      conditions: [
                        { field: "a", operator: "=", value: 1 },
                        { field: "b", operator: "=", value: 2 }
                      ]
                    }, scope: @scope)
        end
      end

      test "raises Tree::InvalidNodeError for a malformed nested entry" do
        assert_raises Tree::InvalidNodeError do
          Query.new(model: @model, params: {
                      combinator: :or,
                      conditions: [
                        { field: "a", operator: "=", value: 1, combinator: :and }
                      ]
                    }, scope: @scope)
        end
      end

      test "normalize applies the field's normalizer to a scalar value" do
        query = Query.new(model: @model, params: {}, scope: @scope)
        field = Field.new(name: "puid", type: :string, association: nil, column: "puid",
                           normalize: ->(v) { v.upcase }, json_key: nil, enum: false)

        assert_equal "ATT1", query.send(:normalize, field, "att1")
      end

      test "normalize applies the field's normalizer to each element of a list value " \
           "(for in/not_in/between-style operators)" do
        query = Query.new(model: @model, params: {}, scope: @scope)
        field = Field.new(name: "puid", type: :string, association: nil, column: "puid",
                           normalize: ->(v) { v.upcase }, json_key: nil, enum: false)

        assert_equal %w[ATT1 ATT2], query.send(:normalize, field, %w[att1 att2])
      end

      test "normalize preserves nil elements within a list value" do
        query = Query.new(model: @model, params: {}, scope: @scope)
        field = Field.new(name: "puid", type: :string, association: nil, column: "puid",
                           normalize: ->(v) { v.upcase }, json_key: nil, enum: false)

        assert_equal [ "ATT1", nil ], query.send(:normalize, field, [ "att1", nil ])
      end

      # A recording scope/model double is enough to assert *which* joins get
      # applied without a real ActiveRecord-backed model: `joined_scope` only
      # calls `#joins`/`#left_outer_joins`/`#distinct`/`#where`, and
      # `arel_node_for` only calls `#arel_table`/`#reflect_on_association` for
      # fields a condition actually references.
      def build_join_recording_scope
        join_calls = []
        scope = Object.new
        scope.define_singleton_method(:joins) { |*names| join_calls << [ :inner, names ]; scope }
        scope.define_singleton_method(:left_outer_joins) { |*names| join_calls << [ :left_outer, names ]; scope }
        scope.define_singleton_method(:distinct) { join_calls << :distinct; scope }
        scope.define_singleton_method(:where) { |_predicate| scope }
        [ scope, join_calls ]
      end

      test "joined_scope only joins associations referenced by a condition, not every declared association" do
        scope, join_calls = build_join_recording_scope

        model = Object.new
        model.define_singleton_method(:arel_table) { Arel::Table.new("samples") }
        model.define_singleton_method(:queryable_json_fields) { [] }
        model.define_singleton_method(:queryable_association_joins) { { file_blob: :inner } }
        model.define_singleton_method(:queryable_fields) do
          {
            "puid" => Field.new(name: "puid", type: :string, association: nil, column: "puid", normalize: nil,
                                 json_key: nil, enum: false),
            "filename" => Field.new(name: "filename", type: :string, association: :file_blob, column: "filename",
                                     normalize: nil, json_key: nil, enum: false)
          }
        end

        Query.new(model:, params: { field: "puid", operator: "=", value: "x" }, scope:).relation

        assert_empty join_calls
      end

      test "joined_scope joins an association referenced by a condition, using its declared join type" do
        scope, join_calls = build_join_recording_scope

        file_blob_klass = Class.new do
          def self.arel_table
            Arel::Table.new("active_storage_blobs")
          end
        end

        model = Object.new
        model.define_singleton_method(:arel_table) { Arel::Table.new("attachments") }
        model.define_singleton_method(:queryable_json_fields) { [] }
        model.define_singleton_method(:queryable_association_joins) { { file_blob: :inner } }
        model.define_singleton_method(:queryable_fields) do
          { "filename" => Field.new(name: "filename", type: :string, association: :file_blob, column: "filename",
                                     normalize: nil, json_key: nil, enum: false) }
        end
        model.define_singleton_method(:reflect_on_association) do |name|
          name == :file_blob ? Struct.new(:klass).new(file_blob_klass) : nil
        end

        Query.new(model:, params: { field: "filename", operator: "=", value: "x" }, scope:).relation

        assert_equal [ [ :inner, [ :file_blob ] ], :distinct ], join_calls
      end
    end
  end
end

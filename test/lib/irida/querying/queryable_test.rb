# frozen_string_literal: true

require "test_helper"

module Irida
  module Querying
    class QueryableTest < ActiveSupport::TestCase
      # Plain Ruby class (not an ActiveRecord model) -- `searchable_attribute`
      # only needs `class_attribute` (ActiveSupport, not AR-specific) to
      # record declarations, so the DSL itself can be exercised without a
      # database-backed model.
      def build_class(&)
        Class.new { include Irida::Querying::Queryable }.tap { |klass| klass.class_eval(&) if block_given? }
      end

      test "searchable_attribute declares a plain string field defaulting column to name" do
        klass = build_class { searchable_attribute :puid }

        field = klass.queryable_fields.fetch("puid")
        assert_equal :string, field.type
        assert_equal "puid", field.column
        assert_nil field.association
      end

      test "searchable_attribute accepts a type, association, and explicit column" do
        klass = build_class do
          searchable_attribute :filename, type: :numeric, association: :file_blob, column: :blob_filename,
                                           join: :inner
        end

        field = klass.queryable_fields.fetch("filename")
        assert_equal :numeric, field.type
        assert_equal :file_blob, field.association
        assert_equal "blob_filename", field.column
      end

      test "searchable_attribute raises when association is given without join" do
        error = assert_raises ArgumentError do
          build_class { searchable_attribute :filename, association: :file_blob }
        end

        assert_match(/without join:/, error.message)
      end

      test "searchable_attribute registers the association's join type" do
        klass = build_class { searchable_attribute :filename, association: :file_blob, join: :inner }

        assert_equal({ file_blob: :inner }, klass.queryable_association_joins)
      end

      test "searchable_attribute raises when the same association is declared with conflicting join types" do
        assert_raises ArgumentError do
          build_class do
            searchable_attribute :filename, association: :file_blob, join: :inner
            searchable_attribute :byte_size, association: :file_blob, join: :left_outer
          end
        end
      end

      test "a single type: :json field defaults its column to metadata and json_key to its name" do
        klass = build_class { searchable_attribute :pipeline_name, type: :json }

        field = klass.queryable_fields.fetch("pipeline_name")
        assert field.json?
        assert_equal "metadata", field.column
        assert_equal "pipeline_name", field.json_key
      end

      test "a single type: :json field accepts an explicit column and json_key alias" do
        klass = build_class do
          searchable_attribute :workflow_name, type: :json, column: :params, json_key: "pipeline_id"
        end

        field = klass.queryable_fields.fetch("workflow_name")
        assert_equal "params", field.column
        assert_equal "pipeline_id", field.json_key
      end

      test "type: :json with fields: registers a JSON container instead of a single field" do
        klass = build_class { searchable_attribute :metadata, type: :json, fields: :all }

        assert_nil klass.queryable_fields["metadata"]
        assert_kind_of JsonFields, klass.queryable_json_fields.first
        assert klass.queryable_json_fields.first.field_for("metadata.anything")
      end

      test "type: :json with a declared fields: Hash is closed unless dynamic: true" do
        klass = build_class do
          searchable_attribute :metadata, type: :json, fields: { "format" => { enum: true } }
        end

        assert klass.queryable_json_fields.first.field_for("metadata.format")
        assert_nil klass.queryable_json_fields.first.field_for("metadata.other")
      end

      test "type: :json fields: container honors a custom prefix and column" do
        klass = build_class do
          searchable_attribute :params, type: :json, fields: :all, prefix: "p.", column: "workflow_params"
        end

        field = klass.queryable_json_fields.first.field_for("p.pipeline_id")
        assert_equal "workflow_params", field.column
        assert_nil klass.queryable_json_fields.first.field_for("params.pipeline_id")
      end

      test "a declared field's normalize: option is applied to the resulting Field" do
        normalizer = ->(value) { value.upcase }
        klass = build_class do
          searchable_attribute :metadata, type: :json, fields: { "type" => { normalize: normalizer } }
        end

        assert_equal normalizer, klass.queryable_json_fields.first.field_for("metadata.type").normalize
      end

      test "more than one JSON container can be declared on the same model with distinct prefixes" do
        klass = build_class do
          searchable_attribute :metadata, type: :json, fields: :all
          searchable_attribute :params, type: :json, fields: :all
        end

        assert_equal 2, klass.queryable_json_fields.size
        assert klass.queryable_json_fields.first.field_for("metadata.anything")
        assert klass.queryable_json_fields.second.field_for("params.anything")
      end

      test "declaring a second JSON container with the same prefix raises" do
        assert_raises ArgumentError do
          build_class do
            searchable_attribute :metadata, type: :json, fields: :all
            searchable_attribute :other_metadata, type: :json, fields: :all, prefix: "metadata."
          end
        end
      end

      test "query delegates to Irida::Querying::Query with the model and given scope" do
        klass = build_class { searchable_attribute :puid }
        scope = Object.new
        captured = nil
        query_double = Class.new do
          define_method(:initialize) { |model:, params:, scope:| captured = { model:, params:, scope: } }
          define_method(:relation) { :compiled_relation }
        end
        Query.stub :new, ->(**kwargs) { query_double.new(**kwargs) } do
          result = klass.query({ field: "puid", operator: "=", value: "x" }, scope: scope)

          assert_equal :compiled_relation, result
        end
        assert_equal klass, captured[:model]
        assert_equal scope, captured[:scope]
      end
    end
  end
end

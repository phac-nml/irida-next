# frozen_string_literal: true

require "test_helper"

module Irida
  module Querying
    class JsonFieldsTest < ActiveSupport::TestCase
      test "fields: :all resolves any key matching the prefix dynamically" do
        fields = JsonFields.new(prefix: "metadata.", column: "metadata")

        field = fields.field_for("metadata.country")

        assert_equal "metadata.country", field.name
        assert_equal "country", field.json_key
        assert_equal "metadata", field.column
        assert_not field.enum
      end

      test "fields: :all returns nil for a name not matching the prefix" do
        fields = JsonFields.new(prefix: "metadata.", column: "metadata")

        assert_nil fields.field_for("name")
      end

      test "a declared Hash resolves its own keys, closed to everything else by default" do
        fields = JsonFields.new(
          prefix: "metadata.",
          column: "metadata",
          fields: { "type" => { enum: true }, "format" => {} }
        )

        type_field = fields.field_for("metadata.type")
        format_field = fields.field_for("metadata.format")

        assert type_field.enum
        assert_not format_field.enum
        assert_nil fields.field_for("metadata.other")
      end

      test "dynamic: true alongside a declared Hash also resolves undeclared keys" do
        fields = JsonFields.new(
          prefix: "metadata.",
          column: "metadata",
          fields: { "type" => { enum: true } },
          dynamic: true
        )

        declared = fields.field_for("metadata.type")
        dynamic = fields.field_for("metadata.other")

        assert declared.enum
        assert_not dynamic.nil?
        assert_not dynamic.enum
      end

      test "a declared key's json_key: option aliases it to a different underlying key" do
        fields = JsonFields.new(
          prefix: "metadata.",
          column: "metadata",
          fields: {
            "pipeline_id" => { enum: true },
            "workflow_name" => { enum: true, json_key: "pipeline_id" }
          }
        )

        canonical = fields.field_for("metadata.pipeline_id")
        alias_field = fields.field_for("metadata.workflow_name")

        assert_equal "pipeline_id", canonical.json_key
        assert_equal "metadata.workflow_name", alias_field.name
        assert_equal "pipeline_id", alias_field.json_key
        assert alias_field.enum
      end

      test "enum: true applies exact-match behavior to every dynamically-resolved key" do
        fields = JsonFields.new(prefix: "metadata.", column: "metadata", enum: true)

        assert fields.field_for("metadata.anything").enum
      end

      test "enum: as an array of bare keys applies exact-match only to those keys" do
        fields = JsonFields.new(prefix: "metadata.", column: "metadata", enum: [ "country" ])

        assert fields.field_for("metadata.country").enum
        assert_not fields.field_for("metadata.city").enum
      end

      test "a declared key's normalize: option is applied to the resulting Field" do
        normalizer = ->(value) { value.upcase }
        fields = JsonFields.new(
          prefix: "metadata.",
          column: "metadata",
          fields: { "type" => { normalize: normalizer } }
        )

        assert_equal normalizer, fields.field_for("metadata.type").normalize
      end

      test "a dynamically-resolved key has no normalize option to attach to" do
        fields = JsonFields.new(prefix: "metadata.", column: "metadata")

        assert_nil fields.field_for("metadata.anything").normalize
      end

      test "#prefix exposes the container's field-name prefix" do
        fields = JsonFields.new(prefix: "metadata.", column: "metadata")

        assert_equal "metadata.", fields.prefix
      end
    end
  end
end

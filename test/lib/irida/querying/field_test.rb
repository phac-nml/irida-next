# frozen_string_literal: true

require "test_helper"

module Irida
  module Querying
    class FieldTest < ActiveSupport::TestCase
      test "retains its searchable field configuration" do
        normalize = ->(value) { value.upcase }
        field = Field.new(
          name: "puid",
          type: :string,
          association: :sample,
          column: "identifier",
          normalize:,
          json_key: nil,
          enum: false
        )

        assert_equal "puid", field.name
        assert_equal :string, field.type
        assert_equal :sample, field.association
        assert_equal "identifier", field.column
        assert_same normalize, field.normalize
        assert_nil field.json_key
        assert_equal false, field.enum
      end

      test "identifies JSON fields" do
        field = Field.new(
          name: "format",
          type: :json,
          association: nil,
          column: "metadata",
          normalize: nil,
          json_key: "format",
          enum: true
        )

        assert field.json?
        assert_not field.associated?
      end

      test "identifies fields on associations" do
        field = Field.new(
          name: "project_name",
          type: :string,
          association: :project,
          column: "name",
          normalize: nil,
          json_key: nil,
          enum: false
        )

        assert field.associated?
        assert_not field.json?
      end

      test "is immutable" do
        field = Field.new(
          name: "puid",
          type: :string,
          association: nil,
          column: "puid",
          normalize: nil,
          json_key: nil,
          enum: false
        )

        assert_raises NoMethodError do
          field.name = "other"
        end
      end
    end
  end
end

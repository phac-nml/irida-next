# frozen_string_literal: true

module Irida
  module Querying
    # Immutable description of a single field declared via
    # `Irida::Querying::Queryable.searchable_attribute`.
    #
    # - name: public key used in query params (e.g. "filename"), decoupled
    #   from the underlying column so a field can be renamed/aliased without
    #   changing the column it reads.
    # - type: :string, :numeric, :date, or :json (JSONB `->>` lookup).
    # - association: association name the column actually lives on, or nil
    #   when it's a column on the model itself.
    # - column: underlying column name. Defaults to `name` for standard
    #   fields; for `type: :json` fields, defaults to "metadata" (the JSONB
    #   column most models' metadata lives in), since `name` is the public
    #   query-param key, not the physical column -- pass `column:` explicitly
    #   for any other JSON/JSONB column.
    # - normalize: optional `->(value)` run on the incoming value before the
    #   predicate is applied (e.g. upcasing a puid).
    # - json_key: JSONB key to extract, only set when `type == :json`.
    # - enum: only meaningful when `type == :json`. JSON values have no fixed
    #   column type, so unlike standard fields, `eq`/`not_eq` on a JSON field
    #   is a *pattern* match by default. Set `enum: true` for a JSON field
    #   whose values are from a known, fixed set (e.g. Attachment's
    #   `metadata.format`) to get a case-insensitive exact match instead.
    Field = Data.define(:name, :type, :association, :column, :normalize, :json_key, :enum) do
      def json?
        type == :json
      end

      def associated?
        !association.nil?
      end
    end
  end
end

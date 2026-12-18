# frozen_string_literal: true

module Irida
  module Querying
    # Declares which of a model's attributes (including fields that live on
    # an association) are searchable, and exposes `Model.query(params)` to
    # run a declarative AND/OR/NOT condition tree against them.
    #
    # This is a parallel, opt-in alternative to the `AdvancedSearchQueryForm`
    # subclasses (`Sample::Query`, `Attachment::Query`, `WorkflowExecution::Query`)
    # and to Ransack's `ransackable_attributes`/`ransackable_associations`.
    # Including it does not change either of those; models can adopt it
    # independently.
    #
    #   class Attachment < ApplicationRecord
    #     include Irida::Querying::Queryable
    #
    #     searchable_attribute :puid
    #     searchable_attribute :created_at, type: :date
    #     searchable_attribute :filename, association: :file_blob, join: :inner
    #     searchable_attribute :metadata, type: :json, fields: {
    #       "type" => { enum: true },
    #       "format" => { enum: true }
    #     }
    #   end
    #
    #   class Sample < ApplicationRecord
    #     include Irida::Querying::Queryable
    #
    #     searchable_attribute :name
    #     searchable_attribute :metadata, type: :json, fields: :all
    #   end
    #
    #   Model.query(
    #     combinator: :or,
    #     conditions: [
    #       { field: "filename", operator: "contains", value: "fastq" },
    #       { field: "puid", operator: "=", value: "ATT1" }
    #     ]
    #   )
    #
    # See `Irida::Querying::Tree` for the condition param shape,
    # `Irida::Querying::Operators` for the full operator set (ported from
    # `AdvancedSearch::OperatorCatalog`), and `Irida::Querying::Query` for why
    # join *type* is configured per association.
    module Queryable
      extend ActiveSupport::Concern

      included do
        class_attribute :queryable_fields, instance_accessor: false, default: {}.freeze
        class_attribute :queryable_association_joins, instance_accessor: false, default: {}.freeze
        class_attribute :queryable_json_fields, instance_accessor: false, default: [].freeze
      end

      class_methods do
        # @param name [Symbol, String] public key used in query params (e.g.
        #   :filename), or the JSON container name when `type: :json` and
        #   `fields:` is given (e.g. :metadata, giving field names like
        #   "metadata.type")
        # @param type [Symbol] :string, :numeric, :date, or :json
        # @param association [Symbol, nil] association the column actually lives on
        # @param column [Symbol, String, nil] underlying column name (defaults to `name`)
        # @param join [Symbol] :left_outer (always safe) or :inner (opt-in
        #   optimization for associations guaranteed present on every row).
        #   Required -- and only meaningful -- when `association` is given;
        #   there's no safe default to fall back on, since only the caller
        #   knows whether the association is guaranteed present on every row.
        # @param normalize [#call, nil] `->(value)` applied to incoming values
        # @param json_key [String, nil] JSONB key to extract for a single JSON
        #   field (not a container, i.e. `fields:` not given); defaults to
        #   `name`. Only used when `type: :json`.
        # @param enum [Boolean, Array<String>] for a single JSON field: a
        #   Boolean, see `Field`. For a JSON container (`fields:` given): the
        #   enum behavior applied to its *dynamically*-resolved keys; see
        #   `JsonFields`.
        # @param fields [:all, Hash, nil] only used when `type: :json`.
        #   Declares `name` as a JSON *container* instead of a single field:
        #   `:all` makes every field name matching `prefix` dynamically
        #   searchable (arbitrary JSON keys, e.g. Sample's user-authored
        #   metadata); a Hash declares a fixed, known set of keys (each bare
        #   key => its own options hash, e.g. `{ "type" => { enum: true } }`,
        #   giving the field name "metadata.type"), closed to other keys
        #   unless `dynamic: true` -- e.g. Attachment's
        #   `type`/`format`/`compression`. A declared key's options may
        #   include `json_key:` to alias a field name to a *different*
        #   underlying key (e.g.
        #   `{ "workflow_name" => { json_key: "pipeline_id" } }`, for a
        #   legacy/renamed field name that should still resolve to the
        #   current key). See `JsonFields`.
        # @param dynamic [Boolean] only used alongside a `fields:` Hash:
        #   whether key names not listed in `fields` but still matching
        #   `prefix` should resolve dynamically. Defaults to false (a
        #   declared Hash is a closed set).
        # @param prefix [String, nil] only used when `fields:` is given;
        #   overrides the default "#{name}." prefix used to build/parse each
        #   key's full field name. More than one JSON container may be
        #   declared on the same model (e.g. a `metadata` column and a
        #   `params` column), as long as each has a distinct `prefix`.
        def searchable_attribute(name, type: :string, association: nil, column: nil, join: nil,
                                  normalize: nil, json_key: nil, enum: false, fields: nil, dynamic: false,
                                  prefix: nil)
          name = name.to_s

          if type == :json && fields
            return register_json_fields(name, column:, fields:, dynamic:, enum:, prefix:)
          end

          association = association&.to_sym
          if association && join.nil?
            raise ArgumentError,
                  "#{self}: searchable_attribute #{name.inspect} declares association: #{association.inspect} " \
                  "without join: (:inner or :left_outer) -- join type must be given explicitly for an " \
                  "associated field, since there's no safe default."
          end

          field = Field.new(
            name:,
            type:,
            association:,
            column: (column || (type == :json ? "metadata" : name)).to_s,
            normalize:,
            json_key: type == :json ? (json_key || name) : nil,
            enum:
          )

          register_association_join(association, join) if association
          self.queryable_fields = queryable_fields.merge(name => field)
        end

        def query(params = {}, scope: all)
          Irida::Querying::Query.new(model: self, params:, scope:).relation
        end

        private

        def register_json_fields(name, column:, fields:, dynamic:, enum:, prefix:)
          container = JsonFields.new(
            prefix: prefix || "#{name}.",
            column: (column || name).to_s,
            fields:,
            dynamic:,
            enum:
          )

          if queryable_json_fields.any? { |existing| existing.prefix == container.prefix }
            raise ArgumentError,
                  "#{self}: a JSON container with prefix #{container.prefix.inspect} is already declared; " \
                  "give #{name.inspect} a distinct prefix: to register more than one JSON column."
          end

          self.queryable_json_fields = queryable_json_fields + [ container ]
        end

        def register_association_join(association, join)
          existing = queryable_association_joins[association]
          if existing && existing != join
            raise ArgumentError,
                  "#{self}: association #{association.inspect} already declared with join: " \
                  "#{existing.inspect}; got #{join.inspect}. All searchable_attribute declarations on the same " \
                  "association must agree on join type."
          end

          self.queryable_association_joins = queryable_association_joins.merge(association => join)
        end
      end
    end
  end
end

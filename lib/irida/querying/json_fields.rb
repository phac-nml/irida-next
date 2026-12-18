# frozen_string_literal: true

module Irida
  module Querying
    # Describes a model's searchable JSON/JSONB fields -- declared via
    # `searchable_attribute name, type: :json, fields: ...` -- built from two
    # complementary sources:
    #
    # - declared keys (`fields` as a Hash): explicit, per-key declarations
    #   (bare key => options), each with their own `enum:` (and, in future,
    #   other per-field options) -- what a model with a small, known set of
    #   JSON keys (e.g. Attachment's metadata `type`/`format`/`compression`)
    #   uses.
    # - a dynamic catch-all (`fields: :all`, or `dynamic: true` alongside a
    #   Hash): any other field name starting with `prefix` (e.g.
    #   "metadata.country") resolves to a JSON lookup for the key after the
    #   prefix, without being declared up front -- what a model whose JSON
    #   keys are arbitrary, user-authored data (e.g. Sample's custom
    #   metadata) relies on, since those keys can't be enumerated.
    #
    # The two are not mutually exclusive: a model can declare a few known
    # enum-like keys while still allowing arbitrary additional keys through
    # the dynamic catch-all (`fields: { ... }, dynamic: true`).
    class JsonFields
      # @param prefix [String] field-name prefix identifying this JSON
      #   container (e.g. "metadata." for a `searchable_attribute :metadata`
      #   declaration); full field names are `"#{prefix}#{key}"`
      # @param column [String] the underlying JSON/JSONB column to extract from
      # @param fields [:all, Hash, nil] `:all` makes every key matching
      #   `prefix` dynamically searchable; a Hash declares a fixed, known set
      #   of bare keys (e.g. `{ "type" => { enum: true } }`, giving the field
      #   name "metadata.type"), closed to other keys unless `dynamic: true`.
      #   A declared key's own options hash may include `json_key:` to alias
      #   it to a *different* underlying key -- e.g.
      #   `{ "workflow_name" => { json_key: "pipeline_id" } }` registers the
      #   legacy field name "metadata.workflow_name" as a read alias for the
      #   "pipeline_id" JSON value, mirroring
      #   `WorkflowExecution::Query#normalize_condition_field`. It may also
      #   include `normalize:` (a `#call`), applied the same way as a
      #   standard field's `searchable_attribute normalize:`. Only meaningful
      #   for declared keys -- dynamically-resolved keys have no per-key
      #   options to attach a normalizer to.
      # @param dynamic [Boolean] whether keys not listed in `fields` but
      #   still matching `prefix` should resolve dynamically, using `enum:`
      #   below. Ignored (always true) when `fields: :all`.
      # @param enum [Boolean, Array<String>] enum behavior applied to
      #   dynamically-resolved keys: false (default) pattern-matches every
      #   key's `text_equals`/`text_not_equals`, true exact-matches every
      #   key, and an array of bare keys exact-matches only those keys --
      #   mirrors `AdvancedSearch::...::ENUM_METADATA_FIELDS`.
      attr_reader :prefix

      def initialize(prefix:, column:, fields: :all, dynamic: false, enum: false)
        @prefix = prefix
        @column = column
        @declared = fields == :all ? {} : fields.to_h { |key, opts| [ key.to_s, (opts || {}).symbolize_keys ] }
        @dynamic = fields == :all || dynamic
        @enum = enum
      end

      def field_for(name)
        return nil unless name.start_with?(@prefix)

        bare_key = name.delete_prefix(@prefix)

        if @declared.key?(bare_key)
          declared_field(name, bare_key, @declared.fetch(bare_key))
        elsif @dynamic
          dynamic_field(name, bare_key)
        end
      end

      private

      def declared_field(name, bare_key, options)
        build_field(name:, json_key: (options[:json_key] || bare_key).to_s, enum: !!options[:enum],
                    normalize: options[:normalize])
      end

      def dynamic_field(name, json_key)
        build_field(name:, json_key:, enum: @enum == true || Array(@enum).include?(json_key))
      end

      def build_field(name:, json_key:, enum:, normalize: nil)
        Field.new(name:, type: :json, association: nil, column: @column, normalize:, json_key:, enum:)
      end
    end
  end
end

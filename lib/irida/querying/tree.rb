# frozen_string_literal: true

module Irida
  module Querying
    # Parses the declarative condition params accepted by `Model.query(...)`
    # into a tree of `Group` (:and/:or/:not combinators) and `Condition`
    # (field/operator/value) nodes.
    #
    # Every node is *either* a leaf condition (`field`/`operator`/`value`) or
    # a group (`combinator` + `conditions`), never a mix of both -- so unlike
    # a design with separate `and:`/`or:`/`not:`/`condition:` keys, there's no
    # way to accidentally combine a condition with a sibling group at the
    # same level; a group's own `conditions` entries recurse into the same
    # two shapes, so nesting is effectively unbounded in shape (up to
    # `MAX_DEPTH`, see below):
    #
    #   Model.query(
    #     combinator: :or,
    #     conditions: [
    #       { field: "filename", operator: "contains", value: "fastq" },
    #       {
    #         combinator: :and,
    #         conditions: [
    #           { field: "puid", operator: "eq", value: "ATT1" },
    #           { combinator: :not, conditions: [ { field: "created_at", operator: "exists", value: nil } ] }
    #         ]
    #       }
    #     ]
    #   )
    #
    # maps onto
    #
    #   input BaseFilterInput {
    #     combinator: FilterCombinator # AND, OR, NOT
    #     conditions: [BaseFilterInput!]
    #     field: String
    #     operator: FilterOperator
    #     value: ValueScalar
    #   }
    #
    # `combinator` defaults to :and when `conditions` is given without one.
    # :not groups must have exactly one entry in `conditions`.
    module Tree
      Group = Data.define(:combinator, :children)
      Condition = Data.define(:field, :operator, :value)

      InvalidNodeError = Class.new(ArgumentError)

      COMBINATORS = %i[and or not].freeze

      # Caps how many levels of nested groups a condition tree may have, so
      # a maliciously (or accidentally) deeply-nested params hash can't blow
      # the Ruby call stack during parsing or produce an Arel tree so large
      # that building/executing its SQL becomes a resource-exhaustion vector.
      # 5 balances flexibility (real filter UIs rarely need more than a
      # couple of nested groups) against keeping that bound small.
      MAX_DEPTH = 5

      # An empty (or absent) top-level params hash is the only case that
      # resolves to an empty, always-true "match everything" group -- the
      # intentional default for `Model.query({})`/`Model.query`. Any other
      # hash -- top-level or nested inside a group's `conditions` -- must
      # match one of the two recognized shapes; see `parse_node`.
      def self.parse(params)
        hash = (params || {}).to_h.symbolize_keys
        return Group.new(combinator: :and, children: []) if hash.empty?

        parse_node(hash, depth: 0)
      end

      def self.parse_node(hash, depth:)
        if depth > MAX_DEPTH
          raise InvalidNodeError, "Query tree is nested more than #{MAX_DEPTH} levels deep"
        end

        hash = hash.to_h.symbolize_keys
        group = hash.key?(:conditions) || hash.key?(:combinator)
        leaf = hash.key?(:field)

        if group && leaf
          raise InvalidNodeError,
                "A node must be either a group (combinator/conditions) or a condition " \
                "(field/operator/value), not both: #{hash.inspect}"
        end

        return parse_condition(hash) if leaf
        return parse_group(hash, depth:) if group

        raise InvalidNodeError,
              "A node must be a group (combinator/conditions) or a condition " \
              "(field/operator/value): #{hash.inspect}"
      end

      def self.parse_group(hash, depth:)
        combinator = (hash[:combinator] || :and).to_sym
        unless COMBINATORS.include?(combinator)
          raise InvalidNodeError, "Unknown combinator #{combinator.inspect}, expected one of #{COMBINATORS.inspect}"
        end

        children = Array(hash[:conditions]).map { |sub_hash| parse_node(sub_hash, depth: depth + 1) }
        if combinator == :not && children.size != 1
          raise InvalidNodeError, "not expects exactly one entry in conditions, got #{children.size}"
        end

        Group.new(combinator:, children:)
      end
      private_class_method :parse_group

      def self.parse_condition(condition)
        Condition.new(field: condition[:field].to_s, operator: condition[:operator].to_s, value: condition[:value])
      end
      private_class_method :parse_condition
    end
  end
end

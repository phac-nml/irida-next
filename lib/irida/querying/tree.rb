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
    # Every group needs a non-empty `conditions` array, and :not groups must
    # have exactly one entry in it.
    module Tree
      Group = Data.define(:combinator, :children)
      Condition = Data.define(:field, :operator, :value)

      InvalidNodeError = Class.new(ArgumentError)

      COMBINATORS = %i[and or not].freeze

      # Caps the size of a condition tree, so a maliciously (or accidentally)
      # deep or wide params hash can't blow the Ruby call stack during parsing
      # or produce SQL so large that building/executing it becomes a
      # resource-exhaustion vector. Real filter UIs rarely need more than a
      # couple of nested groups or a few dozen conditions.
      MAX_DEPTH = 5
      MAX_CONDITIONS = 100

      # An empty (or absent) top-level params hash is the only case that
      # resolves to an empty, always-true "match everything" group -- the
      # intentional default for `Model.query({})`/`Model.query`. Any other
      # hash -- top-level or nested inside a group's `conditions` -- must
      # match one of the two recognized shapes; see `parse_node`.
      def self.parse(params)
        return Group.new(combinator: :and, children: []) if params.nil? || (hash_like?(params) && params.to_h.empty?)

        parse_node(params, depth: 0, count: { conditions: 0 })
      end

      def self.parse_node(node, depth:, count:)
        raise InvalidNodeError, "A node must be a hash, got #{node.inspect}" unless hash_like?(node)

        hash = node.to_h.symbolize_keys
        group = hash.key?(:conditions) || hash.key?(:combinator)
        leaf = hash.key?(:field)

        if group && leaf
          raise InvalidNodeError,
                "A node must be either a group (combinator/conditions) or a condition " \
                "(field/operator/value), not both: #{hash.inspect}"
        end

        return parse_condition(hash, count:) if leaf
        return parse_group(hash, depth:, count:) if group

        raise InvalidNodeError,
              "A node must be a group (combinator/conditions) or a condition " \
              "(field/operator/value): #{hash.inspect}"
      end
      private_class_method :parse_node

      def self.parse_group(hash, depth:, count:)
        if depth >= MAX_DEPTH
          raise InvalidNodeError, "Query tree has more than #{MAX_DEPTH} levels of nested groups"
        end

        combinator = parse_combinator(hash.fetch(:combinator, :and))
        conditions = hash[:conditions]
        unless conditions.is_a?(Array) && conditions.any?
          raise InvalidNodeError, "conditions must be a non-empty array, got #{conditions.inspect}"
        end

        children = conditions.map { |child| parse_node(child, depth: depth + 1, count:) }
        if combinator == :not && children.size != 1
          raise InvalidNodeError, "not expects exactly one entry in conditions, got #{children.size}"
        end

        Group.new(combinator:, children:)
      end
      private_class_method :parse_group

      def self.parse_combinator(value)
        combinator = value.to_sym if value.is_a?(String) || value.is_a?(Symbol)
        return combinator if COMBINATORS.include?(combinator)

        raise InvalidNodeError, "Unknown combinator #{value.inspect}, expected one of #{COMBINATORS.inspect}"
      end
      private_class_method :parse_combinator

      def self.parse_condition(hash, count:)
        count[:conditions] += 1
        if count[:conditions] > MAX_CONDITIONS
          raise InvalidNodeError, "Query tree has more than #{MAX_CONDITIONS} conditions"
        end

        field, operator = hash.values_at(:field, :operator)
        unless [ field, operator ].all? { |part| (part.is_a?(String) || part.is_a?(Symbol)) && part.present? }
          raise InvalidNodeError, "A condition needs a field and operator name: #{hash.inspect}"
        end

        Condition.new(field: field.to_s, operator: operator.to_s, value: hash[:value])
      end
      private_class_method :parse_condition

      def self.hash_like?(node)
        node.is_a?(Hash) || node.is_a?(ActionController::Parameters)
      end
      private_class_method :hash_like?
    end
  end
end

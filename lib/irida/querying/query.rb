# frozen_string_literal: true

module Irida
  module Querying
    # Compiles a declarative AND/OR/NOT condition tree (see
    # `Irida::Querying::Tree`) into a single Arel predicate and applies it to
    # a base relation that has every referenced association joined exactly
    # once.
    #
    # Building one Arel predicate -- instead of combining
    # `ActiveRecord::Relation` objects with `#or` once per OR-branch -- means
    # arbitrarily nested AND/OR/NOT trees never hit Rails' requirement that
    # both sides of `#or` have identical structure (same joins), so this never
    # needs the `where(id: branch.select(:id))` subquery workaround that
    # `AdvancedSearch::Querying` relies on for that reason (see
    # benchmark/advanced_search_group_scope_benchmark.rb for the query-planning
    # cost that workaround carries).
    #
    # Because every condition anywhere in the tree shares one base relation,
    # join *type* -- not just *whether* to join -- becomes the thing that
    # needs to be configured per association (`Field#join`):
    # - :left_outer (the default) never drops a row that doesn't have the
    #   association, so it's always correct regardless of how the field is
    #   combined with the rest of the tree.
    # - :inner is an explicit, per-association opt-in for associations that
    #   are guaranteed present for every row (e.g. Attachment's `file_blob`,
    #   guaranteed by `validates :file, attached: true`): it never drops rows
    #   either, so declaring it is a pure query-planning optimization, not a
    #   correctness tradeoff.
    #
    # Whenever at least one association is joined, the relation is `.distinct`
    # -- joining a to-many association (e.g. a `has_many`) would otherwise
    # multiply base rows, one per matching associated record.
    class Query
      UnknownFieldError = Class.new(ArgumentError)
      InvalidConditionError = Class.new(ArgumentError)

      def initialize(model:, params:, scope: nil)
        @model = model
        @scope = scope || model.all
        @tree = Tree.parse(params)
        @required_associations = Set.new
      end

      def relation
        predicate = compile(@tree)
        predicate.nil? ? joined_scope : joined_scope.where(predicate)
      end

      private

      def compile(node)
        case node
        when Tree::Condition then compile_condition(node)
        when Tree::Group then combine(node.combinator, node.children.filter_map { |child| compile(child) })
        end
      end

      def compile_condition(condition)
        field = resolve_field(condition.field)
        raise UnknownFieldError, "Unknown query field #{condition.field.inspect} for #{@model}" unless field

        unless Operators.allowed?(field.type, condition.operator)
          raise InvalidConditionError,
                "Operator #{condition.operator.inspect} is not allowed on #{field.type} field #{field.name.inspect}"
        end

        @required_associations << field.association if field.associated?
        value = normalize(field, condition.value)
        Operators.build(condition.operator, field:, node: arel_node_for(field), value:)
      end

      # Statically-declared single fields (`searchable_attribute`) take
      # precedence; falls back to the model's JSON container declarations
      # (`searchable_attribute type: :json, fields: ...`), if any, for field
      # names one of them recognizes (declared keys or, when enabled, a
      # dynamic prefix match -- see `JsonFields`). A model may declare more
      # than one JSON container (e.g. distinct `metadata`/`params` columns),
      # so each is tried in declaration order until one resolves the name.
      def resolve_field(name)
        @model.queryable_fields[name] || resolve_json_field(name)
      end

      def resolve_json_field(name)
        @model.queryable_json_fields.each do |container|
          field = container.field_for(name)
          return field if field
        end

        nil
      end

      # Skips normalization for operators like "exists"/"not_exists" that ignore
      # their value (nil), so a normalizer like `->(v) { v.upcase }` doesn't
      # need to special-case a nil value itself. List-shaped values (the
      # "in"/"not_in"/"text_in"/"text_not_in" set operators, and the
      # "between"/"text_between"/"numeric_between"/"date_between" two-element
      # bounds) apply the normalizer to each element individually instead of
      # the array as a whole, so a scalar-oriented normalizer like
      # `->(v) { v.upcase }` keeps working the same way regardless of which
      # operator the condition uses.
      def normalize(field, value)
        return value if field.normalize.nil? || value.nil?
        return value.map { |element| normalize(field, element) } if value.is_a?(Array)

        field.normalize.call(value)
      end

      def combine(combinator, predicates)
        return nil if predicates.empty?

        case combinator
        when :and then predicates.inject { |memo, predicate| memo.and(predicate) }
        when :or then predicates.inject { |memo, predicate| memo.or(predicate) }
        when :not then Arel::Nodes::Not.new(predicates.first)
        end
      end

      def arel_node_for(field)
        klass = field.associated? ? @model.reflect_on_association(field.association).klass : @model
        return klass.arel_table[field.column] unless field.json?

        Arel::Nodes::InfixOperation.new("->>", klass.arel_table[field.column], Arel::Nodes::Quoted.new(field.json_key))
      end

      def joined_scope
        inner, left_outer = @required_associations.partition { |name| @model.queryable_association_joins[name] == :inner }

        scope = @scope
        scope = scope.joins(*inner) if inner.any?
        scope = scope.left_outer_joins(*left_outer) if left_outer.any?
        # Guards against row duplication if a `searchable_attribute` is ever
        # declared on a `has_many` (to-many) association: joining one of
        # those produces one row per matching associated record, which
        # `.distinct` collapses back down to one row per base record. A
        # no-op for the to-one associations this is designed around (e.g.
        # Attachment's `file_blob`).
        (inner.any? || left_outer.any?) ? scope.distinct : scope
      end
    end
  end
end

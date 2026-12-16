# frozen_string_literal: true

module AdvancedSearch
  module Operators
    # Methods for set-based search conditions (in, not_in, text_in, text_not_in)
    module SetOperators
      extend ActiveSupport::Concern

      private

      def condition_in(scope, node, value, field_name)
        # Use case-insensitive matching for metadata fields (both enum and non-enum)
        if metadata_field?(field_name)
          condition_in_metadata(scope, node, value)
        elsif field_name == "name"
          scope.where(bound_in(node.lower, downcase_values(value)))
        else
          # Exact matching for regular fields
          scope.where(homogeneous_in(node, compact_values(value), :in))
        end
      end

      def condition_not_in(scope, node, value, field_name)
        # Use case-insensitive matching for metadata fields (both enum and non-enum)
        if metadata_field?(field_name)
          condition_not_in_metadata(scope, node, value)
        elsif field_name == "name"
          scope.where(bound_in(node.lower, downcase_values(value), negate: true))
        else
          # Exact matching for regular fields
          scope.where(homogeneous_in(node, compact_values(value), :notin))
        end
      end

      # Builds an IN/NOT IN predicate for a plain column attribute that binds its
      # values as query parameters (via Arel::Nodes::HomogeneousIn, the same node
      # ActiveRecord's `where(column: array)` hash form produces) instead of
      # inlining them as SQL literals. HomogeneousIn also type-casts each value
      # for the attribute's actual column type (needed here since "in"/"not_in"
      # apply to numeric and enum columns, not just text).
      #
      # Bound values keep the generated SQL text short regardless of how many IDs
      # are being matched, which reduces the amount of SQL Postgres has to parse
      # per request (IN/NOT IN lists are never cached as named prepared
      # statements by Rails, with or without literals, since their arity varies
      # per request).
      #
      # Falls back to the plain Arel in/not_in predicate for an empty value list,
      # since HomogeneousIn has no empty-array semantics of its own and would
      # otherwise change NOT IN's "matches everything" behavior for an empty list.
      def homogeneous_in(node, values, type)
        return type == :in ? node.in([]) : node.not_in([]) if values.empty?

        Arel::Nodes::HomogeneousIn.new(values, node, type)
      end

      # Builds an IN/NOT IN predicate that binds its values as query parameters,
      # for nodes that aren't a plain column attribute (e.g. `LOWER(column)` or a
      # metadata `->>` extraction) and so can't use Arel::Nodes::HomogeneousIn,
      # which requires the left side to expose a column type caster. Values here
      # are always plain strings (downcased for case-insensitive matching), so no
      # column-specific type casting is needed.
      def bound_in(node, values, negate: false)
        bound_values = values.map { |value| Arel::Nodes::BindParam.new(value) }
        negate ? Arel::Nodes::NotIn.new(node, bound_values) : Arel::Nodes::In.new(node, bound_values)
      end

      def downcase_values(value)
        compact_values(value).map { |v| v.to_s.downcase }
      end

      def compact_values(value)
        Array(value).compact_blank
      end
    end
  end
end

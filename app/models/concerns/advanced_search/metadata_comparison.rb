# frozen_string_literal: true

# Shared filtering logic for metadata specific advanced search.

module AdvancedSearch
  # Includes search methods specific to metadata (comparison and set operations)
  module MetadataComparison
    extend ActiveSupport::Concern

    # Suffix convention for date-type metadata fields
    DATE_FIELD_SUFFIX = "_date"
    METADATA_REGEX = {
      date: '^\\d{4}(-\\d{2}){0,2}$',
      numeric: '^-?\\d+(\\.\\d+)?$'
    }.freeze

    private

    # metadata comparison
    def perform_metadata_comparison(scope, node, value, comparison_method, metadata_key)
      if date_metadata_field?(metadata_key)
        metadata_condition_date_comparison(scope, node, value, comparison_method)
      else
        metadata_condition_numeric_comparison(scope, node, value, comparison_method)
      end
    end

    def metadata_condition_date_comparison(scope, node, value, comparison_method)
      return scope.none unless valid_date_format?(value)

      condition = node.matches_regexp(METADATA_REGEX[:date]).and(
        Arel::Nodes::NamedFunction.new(
          "TO_DATE", [ node, Arel::Nodes::SqlLiteral.new("'YYYY-MM-DD'") ]
        ).public_send(comparison_method, value)
      )

      if comparison_method == :not_eq
        # Include NULL or non-date metadata values in negative comparisons: NULL is not equal to the provided value.
        scope.where(metadata_not_exists(node, METADATA_REGEX[:date]).or(condition))
      else
        scope.where(condition)
      end
    end

    # handles all numeric comparisons (:eq, :not_eq, :gteq, :lteq)
    def metadata_condition_numeric_comparison(scope, node, value, comparison_method)
      return scope.none unless valid_numeric_format?(value)

      condition = node.matches_regexp(METADATA_REGEX[:numeric]).and(
        Arel::Nodes::NamedFunction.new(
          "CAST", [ node.as(Arel::Nodes::SqlLiteral.new("DOUBLE PRECISION")) ]
        ).public_send(comparison_method, value.to_f)
      )

      if comparison_method == :not_eq
        # Include NULL or non-numeric metadata values in negative comparisons: NULL is not equal to the provided value.
        scope.where(metadata_not_exists(node, METADATA_REGEX[:numeric]).or(condition))
      else
        scope
          .where(condition)
      end
    end

    # set operations
    def condition_in_metadata(scope, node, value)
      lower_function = Arel::Nodes::NamedFunction.new("LOWER", [ node ])
      scope.where(bound_in(lower_function, downcase_values(value)))
    end

    def condition_not_in_metadata(scope, node, value)
      lower_function = Arel::Nodes::NamedFunction.new("LOWER", [ node ])
      # Include NULL metadata values in negative set operations: NULL is not in the provided set.
      # This maintains consistency with condition_not_equals, where "not X" includes records without the field.
      scope.where(node.eq(nil).or(bound_in(lower_function, downcase_values(value), negate: true)))
    end

    # exist operations
    def condition_metadata_exists(scope, node, regex_key)
      scope.where(metadata_exists(node, METADATA_REGEX[regex_key]))
    end

    def condition_metadata_not_exists(scope, node, regex_key)
      scope.where(metadata_not_exists(node, METADATA_REGEX[regex_key]))
    end

    # shared methods
    def date_metadata_field?(metadata_key)
      metadata_key.end_with?(DATE_FIELD_SUFFIX)
    end

    def metadata_exists(node, regex)
      node.matches_regexp(regex)
    end

    def metadata_not_exists(node, regex)
      node.eq(nil).or(node.does_not_match_regexp(regex))
    end

    def valid_date_format?(value)
      Date.iso8601(value.to_s)
      true
    rescue ArgumentError
      false
    end

    def valid_numeric_format?(value)
      value.to_s.match?(/\A-?\d+(\.\d+)?\z/)
    end

    # between operation
    def metadata_condition_date_between(scope, node, value)
      casted_node = Arel::Nodes::NamedFunction.new(
        "TO_DATE",
        [ node, Arel::Nodes::SqlLiteral.new("'YYYY-MM-DD'") ]
      )

      scope.where(node.matches_regexp('^\\d{4}-\\d{2}-\\d{2}$').and(
                    casted_node.between(value[0]..value[1])
                  ))
    end
  end
end

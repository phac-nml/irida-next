# frozen_string_literal: true

# Shared plumbing for query-form objects that support:
# - `advanced_query` toggle based on groups
# - optional pagination via Pagy
# - Ransack filtering
# - sorting (including JSONB metadata sorting)
#
# Including classes must provide:
# - `model_class` (e.g., Sample)
# - `filter_column` (e.g., :project_id)
# - `filter_ids` (e.g., project_ids)
# - `ransack_params`
# - `add_condition(scope, condition)`
#
# Optionally override:
# - `search_scope` (defaults to `model_class`)
# - `group_base_scope` (defaults to `model_class`; override when a form's
#   conditions can add different joins across fields, so every group starts
#   pre-joined and stays compatible with `.or`)
module AdvancedSearch
  # Handles query execution with pagination, filtering, and sorting.
  module Querying
    extend ActiveSupport::Concern

    def results(**results_arguments)
      if results_arguments[:limit] || results_arguments[:page]
        pagy_results(results_arguments[:limit], results_arguments[:page])
      else
        non_pagy_results
      end
    end

    private

    def pagy_results(limit, page)
      pagy(ransack_results, limit:, page:, raise_range_error: true)
    end

    def non_pagy_results
      ransack_results
    end

    def ransack_results
      return model_class.none unless valid?

      scope = advanced_query ? advanced_query_scope : filtered_scope
      apply_sort(scope).ransack(ransack_params).result
    end

    def advanced_query_scope
      filtered_scope.and(advanced_query_groups)
    end

    def advanced_query_groups
      groups.map { |group| conditions_scope(group) }.reduce(:or)
    end

    def conditions_scope(group)
      group.conditions.reduce(group_base_scope) do |scope, condition|
        add_condition(scope, condition)
      end
    end

    # Starting scope for a group's conditions. `ActiveRecord::Relation#or`
    # requires both sides to be structurally compatible (e.g. same joins), so
    # if a query form's conditions can add different joins depending on the
    # field being filtered (see `Attachment::Query#add_condition`), override
    # this to apply that join unconditionally. That keeps every group
    # consistent without needing an id-subquery to reconcile them after the
    # fact.
    def group_base_scope
      model_class
    end

    def filtered_scope
      search_scope.where(filter_column => filter_ids)
    end

    def apply_sort(scope)
      return scope unless column.present? && direction.present?

      ordered_scope = if column.starts_with?("metadata.")
                        field = column.delete_prefix("metadata.")
                        scope.order(model_class.metadata_sort(field, direction))
      else
                        scope.order(column => direction)
      end

      # Add tie-breaker sort on id (unless already sorting by id)
      return ordered_scope if column == "id"

      ordered_scope.order(id: direction)
    end

    def search_scope
      model_class
    end
  end
end

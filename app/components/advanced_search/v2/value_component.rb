# frozen_string_literal: true

module AdvancedSearch
  module V2
    # Component for rendering an advanced search value
    class ValueComponent < ::Component
      # rubocop:disable-next Metrics/ParameterLists
      def initialize(conditions_form:, group_index:, condition:, condition_index:, options: nil, datepicker: false)
        @conditions_form = conditions_form
        @group_index = group_index
        @condition = condition
        @condition_index = condition_index
        @options = options
        @datepicker = datepicker
      end

      private

      def selected_values
        Array(@condition.value).compact_blank.map(&:to_s)
      end

      def value_label
        @condition.class.human_attribute_name(:value)
      end

      def datepicker?
        @datepicker
      end

      def range_value(index)
        Array(@condition.value)[index]
      end

      # The range datepicker has a single visible label, so its errors name the start/end date inputs rather than the
      # "Start value"/"End value" attributes they are validated against.
      def date_range_error_messages
        start_errors = @condition.errors.where(:start_value)
        end_errors = @condition.errors.where(:end_value)
        if start_errors.any? { |error| error.type == :blank } && end_errors.any? { |error| error.type == :blank }
          return [ t("components.advanced_search_component.v2.date_range_errors.both_blank") ]
        end

        # an out of order range is flagged on both attributes; one message is enough
        if start_errors.any? { |error| error.type == :greater_than_to }
          end_errors = end_errors.reject { |error| error.type == :lower_than_from }
        end

        start_errors.map { |error| date_range_error_message(:start_date, error) } +
          end_errors.map { |error| date_range_error_message(:end_date, error) }
      end

      def invalid_date_range_inputs
        [ @condition.errors.include?(:start_value), @condition.errors.include?(:end_value) ]
      end

      # i18n-tasks-use t('components.advanced_search_component.v2.date_range_errors.start_date.blank')
      # i18n-tasks-use t('components.advanced_search_component.v2.date_range_errors.start_date.greater_than_to')
      # i18n-tasks-use t('components.advanced_search_component.v2.date_range_errors.start_date.not_a_date')
      # i18n-tasks-use t('components.advanced_search_component.v2.date_range_errors.end_date.blank')
      # i18n-tasks-use t('components.advanced_search_component.v2.date_range_errors.end_date.lower_than_from')
      # i18n-tasks-use t('components.advanced_search_component.v2.date_range_errors.end_date.not_a_date')
      # i18n-tasks-use t('components.advanced_search_component.v2.date_range_errors.start_date.label')
      # i18n-tasks-use t('components.advanced_search_component.v2.date_range_errors.end_date.label')
      def date_range_error_message(side, error)
        scope = "components.advanced_search_component.v2.date_range_errors.#{side}"
        return t("#{scope}.#{error.type}") if I18n.exists?("#{scope}.#{error.type}")

        t("components.advanced_search_component.v2.date_range_errors.fallback",
          label: t("#{scope}.label"), message: error.message)
      end
    end
  end
end

# frozen_string_literal: true

module AdvancedSearch
  module V2
    # Component for rendering an advanced search condition
    class ConditionComponent < ::Component # rubocop:disable Metrics/ClassLength
      # rubocop:disable-next Metrics/ParameterLists
      def initialize(groups_form:, group_index:, condition:, condition_index:, condition_number:, fields: {},
                     operations: [])
        @groups_form = groups_form
        @group_index = group_index
        @condition = condition
        @condition_index = condition_index
        @condition_number = condition_number
        @fields = fields
        @operations = operations
      end

      def value_options
        return nil unless enum_field?

        enum_field_options
      end

      private

      def field_options
        @fields.fetch(:options, [])
      end

      def grouped_field_options
        @fields.fetch(:groups, {})
      end

      def field_label
        @condition.class.human_attribute_name(:field)
      end

      def operator_label
        @condition.class.human_attribute_name(:operator)
      end

      def enum_field?
        field_configuration.fetch(:enum, false)
      end

      def selected_field
        @condition.field.to_s
      end

      def field_options_for_select
        options_for_select(field_options, @condition.field).concat(
          grouped_options_for_select(grouped_field_options, @condition.field)
        )
      end

      def operator_select_options
        operators = field_configuration.fetch(:operators, {})
        if field_configuration.fetch(:grouped, false)
          grouped_options_for_select(grouped_operator_options(operators), @condition.operator)
        else
          options_for_select(operators, @condition.operator)
        end
      end

      def numeric_field?
        field_configuration.fetch(:numeric, false)
      end

      def date_field?
        field_configuration.fetch(:date, false)
      end

      def metadata_date_operator?
        AdvancedSearch::OperatorCatalog.metadata_date_operators.include?(@condition.operator)
      end

      def datepicker_field?
        date_field? || metadata_date_operator?
      end

      def enum_field_config
        field_configuration if enum_field?
      end

      def enum_field_values
        @enum_field_values ||= Array(enum_field_config&.fetch(:values, nil))
      end

      def enum_field_options
        enum_field_values.map { |value| [ enum_field_option_label(value), value ] }
      end

      def enum_field_option_label(value)
        labels = {}
        labels = enum_field_config.fetch(:labels, {}) if enum_field_config
        translation_key = enum_field_config&.fetch(:translation_key, nil)

        return labels[value.to_s] if labels&.key?(value.to_s)
        return I18n.t("#{translation_key}.#{value}", default: value.to_s.humanize) if translation_key

        value.to_s.humanize
      end

      def field_configuration
        configurations = @fields.fetch(:fields, {})
        return configurations[selected_field] if configurations.key?(selected_field)
        return configurations.fetch("metadata", {}) if selected_field.start_with?("metadata.")

        { operators: @operations.fetch("standard", {}) }
      end

      def grouped_operator_options(operators)
        operators.transform_values do |options|
          options.is_a?(Hash) ? options.to_a : options
        end
      end
    end
  end
end

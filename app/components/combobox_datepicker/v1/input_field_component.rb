# frozen_string_literal: true

module ComboboxDatepicker
  module V1
    # Renders the label and text input for the datepicker.
    class InputFieldComponent < ::Component
      # rubocop:disable-next Metrics/ParameterLists
      def initialize(label:, input_id:, error_id:, selected_date:, input_name:, input_aria_label:, required:,
                     errored:, calendar_id:, range: false)
        @label = label
        @input_id = input_id
        @error_id = error_id
        @selected_date = selected_date
        @input_name = input_name
        @input_aria_label = input_aria_label
        @required = required
        @errored = errored # errored boolean from backend validation, allowing us to set aria-describedby
        @calendar_id = calendar_id
        @range = range
      end

      private

      def range?
        @range
      end

      # when range, @selected_date is a [from, to] array; displays as "YYYY-MM-DD - YYYY-MM-DD" once both are present
      def display_value
        return @selected_date unless range?

        from, to = Array(@selected_date)
        return "" if from.blank? || to.blank?

        "#{from} - #{to}"
      end

      def range_from_value
        Array(@selected_date)[0]
      end

      def range_to_value
        Array(@selected_date)[1]
      end
    end
  end
end

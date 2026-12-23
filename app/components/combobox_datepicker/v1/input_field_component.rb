# frozen_string_literal: true

module ComboboxDatepicker
  module V1
    # Renders the label and text input for the datepicker.
    class InputFieldComponent < ::Component
      # rubocop:disable-next Metrics/ParameterLists
      def initialize(label:, input_id:, error_id:, selected_date:, input_name:, input_aria_label:, required:,
                     errored:, calendar_id:, range: false, range_input_labels: nil)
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
        @range_input_labels = range_input_labels
      end

      private

      def range?
        @range
      end

      # [position, accessible name, value] for the separately tabbable start/end inputs
      def range_inputs
        [
          [ "start", range_input_label(0, "range_start_date"), range_start_value, range_input_errored?(0) ],
          [ "end", range_input_label(1, "range_end_date"), range_end_value, range_input_errored?(1) ]
        ]
      end

      # @errored is either a boolean (flags both inputs) or a [start_errored, end_errored] array
      def range_input_errored?(index)
        @errored.is_a?(Array) ? @errored[index].present? : @errored
      end

      def range_input_label(index, key)
        return @range_input_labels[index] if @range_input_labels.present?

        [ @label || @input_aria_label, t("components.datepicker.aria_label.#{key}") ].compact_blank.join(", ")
      end

      # distinct from @error_id, which callers may already use for server-side field errors
      def client_error_id
        "#{@input_id}-input-error"
      end

      def range_describedby
        [ client_error_id, (@error_id if Array(@errored).any?) ].compact.join(" ")
      end

      def range_start_value
        Array(@selected_date)[0]
      end

      def range_end_value
        Array(@selected_date)[1]
      end
    end
  end
end

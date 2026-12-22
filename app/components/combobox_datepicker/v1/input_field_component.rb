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

      def display_value
        @selected_date
      end

      # [position, accessible name, value] for the separately tabbable start/end inputs
      def range_inputs
        [
          [ "from", range_input_label("range_from"), range_from_value ],
          [ "to", range_input_label("range_to"), range_to_value ]
        ]
      end

      def range_input_label(key)
        [ @label || @input_aria_label, t("components.datepicker.aria_label.#{key}") ].compact_blank.join(", ")
      end

      # distinct from @error_id, which callers may already use for server-side field errors
      def client_error_id
        "#{@input_id}-input-error"
      end

      def range_describedby
        [ client_error_id, (@error_id if @errored) ].compact.join(" ")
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

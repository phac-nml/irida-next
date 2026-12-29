# frozen_string_literal: true

require "test_helper"

module ComboboxDatepicker
  module V1
    class ComponentTest < ViewComponent::TestCase
      def render_range(**args)
        render_inline(ComboboxDatepicker::V1::Component.new(
                        id: "test", input_name: "q[value][]", label: "Created", min_date: nil, range: true, **args
                      ))
      end

      test "range inputs default to the label combined with start and end date" do
        render_range

        assert_selector "input#test-input-start[aria-label='Created, Start date']"
        assert_selector "input#test-input-end[aria-label='Created, End date']"
      end

      test "range inputs use caller-supplied accessible names" do
        render_range(range_input_labels: [ "Start date", "End date" ])

        assert_selector "input#test-input-start[aria-label='Start date']"
        assert_selector "input#test-input-end[aria-label='End date']"
      end
    end
  end
end

# frozen_string_literal: true

require "test_helper"

module AdvancedSearch
  class DateRangeValueComponentTest < ViewComponent::TestCase
    def render_range(value: [ "", "" ], errors: [])
      condition = Attachment::SearchCondition.new(field: "created_at", operator: "between", value:)
      errors.each { |attribute, type| condition.errors.add(attribute, type) }
      form = ActionView::Helpers::FormBuilder.new("q[groups_attributes][0][conditions_attributes][0]", condition,
                                                  vc_test_controller.view_context, {})
      render_inline(AdvancedSearch::DateRangeValueComponent.new(conditions_form: form, condition:))
      %w[startDatepickerInput endDatepickerInput].map do |target|
        page.find("input[data-combobox-datepicker--v1--input-target='#{target}']")
      end
    end

    %i[en fr].each do |locale|
      test "labels the range inputs as start and end date in #{locale}" do
        I18n.with_locale(locale) do
          labels = render_range.map { |input| input["aria-label"] }

          expected = locale == :en ? [ "Start date", "End date" ] : [ "Date de début", "Date de fin" ]
          assert_equal expected, labels
        end
      end
    end

    test "shows a single message when both dates of a range are blank" do
      inputs = render_range(errors: [ %i[start_value blank], %i[end_value blank] ])

      assert_text "Enter a start and end date."
      assert_no_text "can't be blank"
      assert_equal [ "true", "true" ], inputs.map { |input| input["aria-invalid"] }
    end

    test "names and flags only the blank date of a range" do
      inputs = render_range(value: [ "2024-01-01", "" ], errors: [ %i[end_value blank] ])

      assert_text "End date can't be blank"
      assert_no_text "End value"
      assert_equal [ nil, "true" ], inputs.map { |input| input["aria-invalid"] }
    end

    test "shows one message for an out of order date range" do
      inputs = render_range(value: [ "2024-02-01", "2024-01-01" ],
                            errors: [ %i[start_value greater_than_to], %i[end_value lower_than_from] ])

      assert_text "Start date must be on or before the end date"
      assert_no_text "End date must be on or after the start date"
      assert_equal [ "true", "true" ], inputs.map { |input| input["aria-invalid"] }
    end
  end
end

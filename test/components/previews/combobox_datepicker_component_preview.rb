# frozen_string_literal: true

class ComboboxDatepickerComponentPreview < ViewComponent::Preview
  include ViewHelper

  def default
    combobox_datepicker(id: "test_id", input_name: "test_input_name")
  end

  def with_no_min_date
    combobox_datepicker(id: "test_id", input_name: "test_input_name", min_date: nil)
  end

  def with_selected_date
    combobox_datepicker(
      id: "test_id",
      input_name: "test_input_name",
      selected_date: Time.zone.today + 7.days
    )
  end

  def with_selected_date_and_no_min_date
    combobox_datepicker(
      id: "test_id",
      input_name: "test_input_name",
      min_date: nil,
      selected_date: Time.zone.today + 7.days
    )
  end

  def with_min_date_and_max_date
    combobox_datepicker(
      id: "test_id",
      input_name: "test_input_name",
      max_date: 364.days.from_now
    )
  end

  def with_range
    combobox_datepicker(
      id: "test_id",
      input_name: "test_input_name[]",
      input_aria_label: "Date range",
      min_date: nil,
      range: true
    )
  end

  def with_selected_range
    combobox_datepicker(
      id: "test_id",
      input_name: "test_input_name[]",
      input_aria_label: "Date range",
      min_date: nil,
      selected_date: [ (Time.zone.today - 7.days).to_s, Time.zone.today.to_s ],
      range: true
    )
  end

  def with_range_and_min_date_and_max_date
    combobox_datepicker(
      id: "test_id",
      input_name: "test_input_name[]",
      input_aria_label: "Date range",
      max_date: 30.days.from_now,
      range: true
    )
  end
end

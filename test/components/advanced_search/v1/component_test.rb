# frozen_string_literal: true

require "test_helper"

module AdvancedSearch
  module V1
    class ComponentTest < ViewComponent::TestCase
      def build_form(search)
        ActionView::Helpers::FormBuilder.new(:q, search, ActionController::Base.new.view_context, {})
      end

      test "renders datepickers for configured date fields" do
        search = Attachment::Query.new(
          groups: [
            Attachment::SearchGroup.new(
              conditions: [ Attachment::SearchCondition.new(field: "created_at", operator: "=", value: "2024-01-01") ]
            )
          ]
        )

        html = ApplicationController.render(
          AdvancedSearch::V1::Component.new(form: build_form(search), search:, fields: AdvancedSearch::Fields.for_attachments),
          layout: false
        )
        fragment = Nokogiri::HTML::DocumentFragment.parse(html)
        created_at_fieldset = fragment.at_css('fieldset[data-advanced-search-selected-field="created_at"]')
        datepicker = created_at_fieldset.at_css("[data-controller]")

        assert_equal "combobox-datepicker--v1--input", datepicker["data-controller"]
      end

      test "renders a single range datepicker for a date field with the between operator" do
        search = Attachment::Query.new(
          groups: [
            Attachment::SearchGroup.new(
              conditions: [
                Attachment::SearchCondition.new(field: "created_at", operator: "between",
                                                 value: [ "2024-01-01", "2024-01-31" ])
              ]
            )
          ]
        )

        html = ApplicationController.render(
          AdvancedSearch::V1::Component.new(form: build_form(search), search:, fields: AdvancedSearch::Fields.for_attachments),
          layout: false
        )
        fieldset = Nokogiri::HTML::DocumentFragment.parse(html)
                                                  .at_css('fieldset[data-advanced-search-selected-field="created_at"]')
        hidden_inputs = fieldset.css('input[type="hidden"][name$="[value][]"]')

        assert_equal 1, fieldset.css("div.value").size
        assert_equal "true", fieldset.at_css('[data-controller="combobox-datepicker--v1--input"]')[
          "data-combobox-datepicker--v1--input-range-value"
        ]
        assert_equal [ "2024-01-01", "2024-01-31" ], hidden_inputs.map { |input| input["value"] } # rubocop:disable Rails/Pluck
      end

      test "uses standard enum operators for metadata enum fields when metadata operators are disabled" do
        Flipper.disable(:advanced_search_metadata_operators)

        search = Sample::Query.new(
          groups: [
            Sample::SearchGroup.new(
              conditions: [ Sample::SearchCondition.new(field: "metadata.country", operator: "in", value: %w[Canada]) ]
            )
          ]
        )
        fields = AdvancedSearch::Fields.build(
          options: [ %w[Country metadata.country] ],
          enum_configurations: {
            "metadata.country" => { values: %w[Canada Mexico] }
          }
        )

        html = ApplicationController.render(
          AdvancedSearch::V1::Component.new(form: build_form(search), search:, fields:),
          layout: false
        )
        fragment = Nokogiri::HTML::DocumentFragment.parse(html)
        metadata_fieldset = fragment.at_css('fieldset[data-advanced-search-selected-field="metadata.country"]')
        operator_values = metadata_fieldset.css('select[name*="[operator]"] option').map { |o| o["value"] } # rubocop:disable Rails/Pluck

        assert_not_empty operator_values
        assert_includes operator_values, "in"
        assert_includes operator_values, "not_in"
        assert_not_includes operator_values, "text_equals"
      end

      test "renders grouped metadata operators without invalid optgroup attributes" do
        Flipper.enable(:advanced_search_metadata_operators)
        search = Sample::Query.new(
          groups: [
            Sample::SearchGroup.new(
              conditions: [ Sample::SearchCondition.new(field: "metadata.notes", operator: "text_equals",
                                                       value: "note") ]
            )
          ]
        )
        fields = AdvancedSearch::Fields.build(options: [])

        html = ApplicationController.render(
          AdvancedSearch::V1::Component.new(form: build_form(search), search:, fields:),
          layout: false
        )
        fragment = Nokogiri::HTML::DocumentFragment.parse(html)
        invalid_optgroup_attributes = fragment.css("optgroup").flat_map do |group|
          group.attribute_nodes.map(&:name) - [ "label", "disabled" ]
        end

        assert_includes html, "optgroup"
        assert_empty invalid_optgroup_attributes
      end
      test "renders a datepicker for metadata date operators" do
        Flipper.enable(:advanced_search_metadata_operators)
        search = Sample::Query.new(
          groups: [
            Sample::SearchGroup.new(
              conditions: [
                Sample::SearchCondition.new(field: "metadata.collection_date", operator: "date_equals",
                                             value: "2024-01-01")
              ]
            )
          ]
        )
        fields = AdvancedSearch::Fields.build(options: [ %w[Collection\ Date metadata.collection_date] ], groups: {})

        html = ApplicationController.render(
          AdvancedSearch::V1::Component.new(form: build_form(search), search:, fields:),
          layout: false
        )
        fragment = Nokogiri::HTML::DocumentFragment.parse(html)
        metadata_fieldset = fragment.at_css('fieldset[data-advanced-search-selected-field="metadata.collection_date"]')
        datepicker = metadata_fieldset.at_css("[data-controller]")

        assert_equal "combobox-datepicker--v1--input", datepicker["data-controller"]
      end

      test "renders a single range datepicker for the metadata date_between operator" do
        Flipper.enable(:advanced_search_metadata_operators)
        search = Sample::Query.new(
          groups: [
            Sample::SearchGroup.new(
              conditions: [
                Sample::SearchCondition.new(field: "metadata.collection_date", operator: "date_between",
                                             value: %w[2024-01-01 2024-02-01])
              ]
            )
          ]
        )
        fields = AdvancedSearch::Fields.build(options: [ %w[Collection\ Date metadata.collection_date] ], groups: {})

        html = ApplicationController.render(
          AdvancedSearch::V1::Component.new(form: build_form(search), search:, fields:),
          layout: false
        )
        metadata_fieldset = Nokogiri::HTML::DocumentFragment.parse(html)
                                                          .at_css('fieldset[data-advanced-search-selected-field="metadata.collection_date"]')
        datepickers = metadata_fieldset.css("[data-controller='combobox-datepicker--v1--input']")
        hidden_inputs = metadata_fieldset.css('input[type="hidden"][name$="[value][]"]')

        assert_equal 1, datepickers.size
        assert_equal "true", datepickers.first["data-combobox-datepicker--v1--input-range-value"]
        assert_equal %w[2024-01-01 2024-02-01], hidden_inputs.map { |input| input["value"] } # rubocop:disable Rails/Pluck
      end

      test "does not render a datepicker for metadata date_exists operator" do
        Flipper.enable(:advanced_search_metadata_operators)
        search = Sample::Query.new(
          groups: [
            Sample::SearchGroup.new(
              conditions: [
                Sample::SearchCondition.new(field: "metadata.collection_date", operator: "date_exists", value: nil)
              ]
            )
          ]
        )
        fields = AdvancedSearch::Fields.build(options: [ %w[Collection\ Date metadata.collection_date] ], groups: {})

        html = ApplicationController.render(
          AdvancedSearch::V1::Component.new(form: build_form(search), search:, fields:),
          layout: false
        )
        fragment = Nokogiri::HTML::DocumentFragment.parse(html)
        metadata_fieldset = fragment.at_css('fieldset[data-advanced-search-selected-field="metadata.collection_date"]')
        datepicker = metadata_fieldset.at_css("[data-controller='combobox-datepicker--v1--input']")

        assert_nil datepicker
      end
    end
  end
end

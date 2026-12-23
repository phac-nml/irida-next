# frozen_string_literal: true

require "test_helper"

module AdvancedSearch
  module V2
    class BuilderComponentTest < ViewComponent::TestCase
      def build_form(search)
        ActionView::Helpers::FormBuilder.new(:q, search, ActionController::Base.new.view_context, {})
      end

      def render_builder(search:, fields: nil, sample_fields: [], metadata_fields: [])
        ApplicationController.render(
          AdvancedSearch::V2::BuilderComponent.new(
            form: build_form(search), search:, fields:, sample_fields:, metadata_fields:
          ),
          layout: false
        )
      end

      %i[en fr].each do |locale|
        test "renders accessible group help and translated dividers in #{locale}" do
          I18n.with_locale(locale) do
            search = Sample::Query.new(groups: [ Sample::SearchGroup.new ])
            html = Nokogiri::HTML.fragment(render_builder(search:))
            groups = html.css("fieldset[data-advanced-search--v2--builder-target='groupsContainer']")
            assert_equal 2, groups.size # Existing group plus the new-group template.
            %w[and or].each do |connective|
              divider = html.at_css("[data-advanced-search-connective='#{connective}']")
              assert_equal I18n.t("components.advanced_search_component.v2.connective.#{connective}"),
                           divider.text.strip
              assert_equal "true", divider["aria-hidden"]
              assert_empty divider.css("[name]")
            end
          end
        end
      end

      test "derives sample fields when no explicit fields are provided" do
        search = Sample::Query.new(
          groups: [ Sample::SearchGroup.new(conditions: [ Sample::SearchCondition.new(field: "name", operator: "=",
                                                                                    value: "sample") ]) ]
        )

        html = render_builder(search:, fields: nil, sample_fields: %w[name], metadata_fields: %w[country])

        assert_includes html, 'advanced-search--v2--builder-target="conditionTemplate"'
        assert_includes html, "metadata.country"
      end

      test "renders enum value options and enum operators for enum fields" do
        Flipper.enable(:advanced_search_metadata_operators)
        search = Sample::Query.new(
          groups: [
            Sample::SearchGroup.new(
              conditions: [
                Sample::SearchCondition.new(field: "metadata.country", operator: "text_in", value: %w[Canada]),
                Sample::SearchCondition.new(field: "name", operator: "in", value: %w[alpha]),
                Sample::SearchCondition.new(field: "metadata.notes", operator: "text_equals", value: "note")
              ]
            )
          ]
        )
        fields = AdvancedSearch::Fields.build(
          options: [ %w[Name name] ],
          enum_configurations: {
            "metadata.country" => { values: %w[Canada Mexico], labels: { "Canada" => "Canada Label" } },
            "name" => { values: %w[alpha], translation_key: "components.advanced_search_component.operations.standard" }
          }
        )

        html = render_builder(search:, fields:)

        # labels branch, humanize fallback branch, and translation_key branch of the enum label helper
        assert_includes html, "Canada Label"
        assert_includes html, "Mexico"
        assert_includes html, "Alpha"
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

        html = render_builder(search:, fields:)
        fragment = Nokogiri::HTML::DocumentFragment.parse(html)
        metadata_fieldset = fragment.at_css('fieldset[data-advanced-search-selected-field="metadata.country"]')
        operator_values = metadata_fieldset.css('select[name*="[operator]"] option').map { |o| o["value"] } # rubocop:disable Rails/Pluck

        assert_not_empty operator_values
        assert_includes operator_values, "in"
        assert_includes operator_values, "not_in"
        assert_not_includes operator_values, "text_equals"
      end

      test "renders grouped metadata operators for non-enum metadata fields" do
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

        html = render_builder(search:, fields:)
        fragment = Nokogiri::HTML::DocumentFragment.parse(html)
        invalid_optgroup_attributes = fragment.css("optgroup").flat_map do |group|
          group.attribute_nodes.map(&:name) - [ "label", "disabled" ]
        end

        assert_includes html, "optgroup"
        assert_empty invalid_optgroup_attributes
      end

      test "restricts byte_size operator options to numeric operators only" do
        search = Attachment::Query.new(
          groups: [
            Attachment::SearchGroup.new(
              conditions: [
                Attachment::SearchCondition.new(field: "byte_size", operator: "=", value: "100"),
                Attachment::SearchCondition.new(field: "filename", operator: "contains", value: "fastq")
              ]
            )
          ]
        )
        fields = AdvancedSearch::Fields.for_attachments

        html = render_builder(search:, fields:)
        fragment = Nokogiri::HTML::DocumentFragment.parse(html)

        byte_size_fieldset = fragment.at_css('fieldset[data-advanced-search-selected-field="byte_size"]')
        filename_fieldset = fragment.at_css('fieldset[data-advanced-search-selected-field="filename"]')

        byte_size_operator_values = byte_size_fieldset.css('select[name*="[operator]"] option').map { |o| o["value"] } # rubocop:disable Rails/Pluck
        filename_operator_values = filename_fieldset.css('select[name*="[operator]"] option').map { |o| o["value"] } # rubocop:disable Rails/Pluck

        assert_not_includes byte_size_operator_values, "contains"
        assert_includes filename_operator_values, "contains"
      end

      test "restricts created_at operator options to date operators only" do
        search = Attachment::Query.new(
          groups: [
            Attachment::SearchGroup.new(
              conditions: [
                Attachment::SearchCondition.new(field: "created_at", operator: "=", value: "2024-01-01"),
                Attachment::SearchCondition.new(field: "filename", operator: "contains", value: "fastq")
              ]
            )
          ]
        )
        fields = AdvancedSearch::Fields.for_attachments

        html = render_builder(search:, fields:)
        fragment = Nokogiri::HTML::DocumentFragment.parse(html)

        created_at_fieldset = fragment.at_css('fieldset[data-advanced-search-selected-field="created_at"]')
        filename_fieldset = fragment.at_css('fieldset[data-advanced-search-selected-field="filename"]')
        datepicker = created_at_fieldset.at_css("[data-controller]")

        created_at_operator_values =
          created_at_fieldset.css('select[name*="[operator]"] option').map { |o| o["value"] } # rubocop:disable Rails/Pluck
        filename_operator_values = filename_fieldset.css('select[name*="[operator]"] option').map { |o| o["value"] } # rubocop:disable Rails/Pluck

        assert_not_includes created_at_operator_values, "contains"
        assert_not_includes created_at_operator_values, "in"
        assert_includes created_at_operator_values, "between"
        assert_includes filename_operator_values, "contains"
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
        fields = AdvancedSearch::Fields.for_attachments

        html = render_builder(search:, fields:)
        fragment = Nokogiri::HTML::DocumentFragment.parse(html)

        created_at_fieldset = fragment.at_css('fieldset[data-advanced-search-selected-field="created_at"]')

        value_containers = created_at_fieldset.css("div.value")
        start_input = created_at_fieldset.at_css('input[data-combobox-datepicker--v1--input-target="startDatepickerInput"]')
        end_input = created_at_fieldset.at_css('input[data-combobox-datepicker--v1--input-target="endDatepickerInput"]')
        hidden_inputs = created_at_fieldset.css('input[type="hidden"][name$="[value][]"]')

        assert_equal 1, value_containers.size
        assert_equal [ "2024-01-01", "2024-01-31" ], [ start_input["value"], end_input["value"] ]
        assert_nil start_input["name"]
        assert_nil end_input["name"]
        assert_equal 2, hidden_inputs.size
        assert_equal [ "2024-01-01", "2024-01-31" ], hidden_inputs.map { |input| input["value"] } # rubocop:disable Rails/Pluck
        assert_equal "true",
                     created_at_fieldset.at_css('[data-controller="combobox-datepicker--v1--input"]')[
                       "data-combobox-datepicker--v1--input-range-value"
                     ]
      end

      %i[en fr].each do |locale|
        test "labels the range datepicker inputs as start and end date in #{locale}" do
          I18n.with_locale(locale) do
            condition = Attachment::SearchCondition.new(field: "created_at", operator: "between", value: [ "", "" ])
            search = Attachment::Query.new(groups: [ Attachment::SearchGroup.new(conditions: [ condition ]) ])
            fieldset = Nokogiri::HTML::DocumentFragment.parse(
              render_builder(search:, fields: AdvancedSearch::Fields.for_attachments)
            ).at_css('fieldset[data-advanced-search-selected-field="created_at"]')

            labels = %w[startDatepickerInput endDatepickerInput].map do |target|
              fieldset.at_css("input[data-combobox-datepicker--v1--input-target='#{target}']")["aria-label"]
            end
            expected = locale == :en ? [ "Start date", "End date" ] : [ "Date de début", "Date de fin" ]
            assert_equal expected, labels
          end
        end
      end

      def render_date_range_errors(value:, errors:)
        condition = Attachment::SearchCondition.new(field: "created_at", operator: "between", value:)
        errors.each { |attribute, type| condition.errors.add(attribute, type) }
        search = Attachment::Query.new(groups: [ Attachment::SearchGroup.new(conditions: [ condition ]) ])
        fieldset = Nokogiri::HTML::DocumentFragment.parse(
          render_builder(search:, fields: AdvancedSearch::Fields.for_attachments)
        ).at_css('fieldset[data-advanced-search-selected-field="created_at"]')
        inputs = %w[startDatepickerInput endDatepickerInput].map do |target|
          fieldset.at_css("input[data-combobox-datepicker--v1--input-target='#{target}']")
        end

        [ fieldset.text.squish, inputs.map { |input| input["aria-invalid"] } ]
      end

      test "shows a single message when both dates of a range are blank" do
        text, invalid = render_date_range_errors(value: [ "", "" ],
                                                 errors: [ %i[start_value blank], %i[end_value blank] ])

        assert_includes text, "Enter a start and end date."
        assert_not_includes text, "can't be blank"
        assert_equal [ "true", "true" ], invalid
      end

      test "names and flags only the blank date of a range" do
        text, invalid = render_date_range_errors(value: [ "2024-01-01", "" ], errors: [ %i[end_value blank] ])

        assert_includes text, "End date can't be blank"
        assert_not_includes text, "End value"
        assert_equal [ nil, "true" ], invalid
      end

      test "shows one message for an out of order date range" do
        text, invalid = render_date_range_errors(value: [ "2024-02-01", "2024-01-01" ],
                                                 errors: [ %i[start_value greater_than_to],
                                                           %i[end_value lower_than_from] ])

        assert_includes text, "Start date must be on or before the end date"
        assert_not_includes text, "End date must be on or after the start date"
        assert_equal [ "true", "true" ], invalid
      end
    end
  end
end

# frozen_string_literal: true

require "test_helper"

class AdvancedSearch::FieldsTest < ActiveSupport::TestCase # rubocop:disable Style/ClassAndModuleChildren
  test "for_samples returns options and grouped metadata fields" do
    fields = AdvancedSearch::Fields.for_samples(
      sample_fields: %w[name puid],
      metadata_fields: %w[country food]
    )

    assert_equal %i[fields groups options], fields.keys.sort
    assert_equal 2, fields[:options].count
    assert_equal [ I18n.t("samples.table_component.name"), "name" ], fields[:options][0]
    assert_equal [ I18n.t("samples.table_component.puid"), "puid" ], fields[:options][1]

    metadata_group_label = I18n.t("components.advanced_search_component.operation.metadata_fields")
    assert_equal [ [ "country", "metadata.country" ], [ "food", "metadata.food" ] ], fields[:groups][metadata_group_label]
  end

  test "for_samples omits the metadata group when there are no metadata fields" do
    fields = AdvancedSearch::Fields.for_samples(sample_fields: %w[name], metadata_fields: [])

    assert_empty fields[:groups]
  end

  test "for_samples returns unified field configurations" do
    Flipper.disable(:advanced_search_metadata_operators)

    fields = AdvancedSearch::Fields.for_samples(
      sample_fields: %w[name created_at],
      metadata_fields: %w[country]
    )

    assert_equal(
      AdvancedSearch::OperatorCatalog.ui_options(metadata_operators_enabled: false).fetch("standard"),
      fields[:fields]["name"][:operators]
    )
    assert fields[:fields]["created_at"][:date]
    assert_equal AdvancedSearch::OperatorCatalog.date_operator_options, fields[:fields]["created_at"][:operators]
    assert fields[:fields]["metadata"][:metadata]
    assert_equal false, fields[:fields]["metadata"][:enum]
    assert_equal false, fields[:fields]["metadata"][:grouped]
    assert_empty fields[:fields]["metadata"][:date_operators]
  end

  test "for_samples exposes metadata date operators on grouped metadata fields" do
    Flipper.enable(:advanced_search_metadata_operators)

    fields = AdvancedSearch::Fields.for_samples(sample_fields: %w[name], metadata_fields: %w[collection_date])

    assert_equal AdvancedSearch::OperatorCatalog.metadata_date_operators,
                 fields[:fields]["metadata.collection_date"][:date_operators]
    assert_not_includes fields[:fields]["metadata.collection_date"][:date_operators], "date_exists"
    assert_empty fields[:fields]["name"][:date_operators]
  end

  test "for_attachments reuses attachment table labels for metadata fields" do
    fields = AdvancedSearch::Fields.for_attachments

    metadata_group_label = I18n.t("components.advanced_search_component.operation.metadata_fields")
    assert_equal [
      [ I18n.t("components.attachments.table_component.type"), "metadata.type" ],
      [ I18n.t("components.attachments.table_component.format"), "metadata.format" ],
      [ I18n.t("components.attachments.table_component.compression"), "metadata.compression" ]
    ],
                 fields[:groups][metadata_group_label]
  end

  test "for_attachments uses standard enum operators for metadata enums when metadata operators are disabled" do
    Flipper.disable(:advanced_search_metadata_operators)

    fields = AdvancedSearch::Fields.for_attachments

    configuration = fields[:fields]["metadata.type"]
    assert configuration[:enum]
    assert configuration[:metadata]
    assert_equal false, configuration[:grouped]
    assert_equal %w[assembly pe illumina_pe], configuration[:values]
    assert_equal Attachment::FORMAT_REGEX.keys, fields[:fields]["metadata.format"][:values]
    assert_equal %w[none gzip], fields[:fields]["metadata.compression"][:values]
    assert_equal(
      AdvancedSearch::OperatorCatalog.enum_operator_options(metadata_operators_enabled: false).fetch("standard"),
      configuration[:operators]
    )
  end

  test "for_attachments uses metadata enum operators for metadata enums when metadata operators are enabled" do
    Flipper.enable(:advanced_search_metadata_operators)

    fields = AdvancedSearch::Fields.for_attachments

    configuration = fields[:fields]["metadata.type"]
    assert configuration[:enum]
    assert configuration[:metadata]
    assert_equal false, configuration[:grouped]
    assert_equal(
      AdvancedSearch::OperatorCatalog.enum_operator_options(metadata_operators_enabled: true).fetch("metadata"),
      configuration[:operators]
    )
  ensure
    Flipper.disable(:advanced_search_metadata_operators)
  end

  test "for_workflow_executions returns workflow labels and metadata grouping" do
    field_configuration = WorkflowExecution::FieldConfiguration.new(pipelines: [])

    fields = AdvancedSearch::Fields.for_workflow_executions(field_configuration:)

    assert_includes fields[:options], [ I18n.t("workflow_executions.table_component.id"), "id" ]
    assert_includes fields[:options], [ I18n.t("workflow_executions.table_component.run_id"), "run_id" ]
    assert_includes fields[:options], [ I18n.t("workflow_executions.table_component.state"), "state" ]

    metadata_group_label = I18n.t("components.advanced_search_component.operation.metadata_fields")
    assert_includes fields[:groups][metadata_group_label],
                    [ I18n.t("workflow_executions.table_component.workflow_name"), "metadata.pipeline_id" ]
    assert_includes fields[:groups][metadata_group_label],
                    [ I18n.t("workflow_executions.table_component.workflow_version"), "metadata.workflow_version" ]
  end

  test "for_workflow_executions includes enum configurations from the field configuration" do
    fields = AdvancedSearch::Fields.for_workflow_executions

    assert fields[:fields]["state"][:enum]
    assert fields[:fields]["metadata.pipeline_id"][:enum]
    assert fields[:fields]["metadata.workflow_version"][:enum]
    assert fields[:fields]["metadata.pipeline_id"][:metadata]
    assert_equal false, fields[:fields]["metadata.pipeline_id"][:grouped]
  end

  test "unified field configurations mark metadata operators as grouped" do
    Flipper.enable(:advanced_search_metadata_operators)

    fields = AdvancedSearch::Fields.for_samples(
      sample_fields: %w[name],
      metadata_fields: %w[country]
    )

    assert fields[:fields]["metadata"][:grouped]
    assert fields[:fields]["metadata.country"][:grouped]
  ensure
    Flipper.disable(:advanced_search_metadata_operators)
  end
end

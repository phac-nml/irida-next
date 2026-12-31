# frozen_string_literal: true

require "test_helper"

class MetadataTemplateTest < ActiveSupport::TestCase
  setup do
    @user = users(:john_doe)
    @valid_metadata_template = metadata_templates(:valid_metadata_template)
  end

  test "valid metadata template" do
    assert @valid_metadata_template.valid?
    assert_not_nil @valid_metadata_template.name
  end

  test "invalid without name" do
    @valid_metadata_template.name = nil
    assert_not @valid_metadata_template.valid?
    assert_not_nil @valid_metadata_template.errors[:name]
  end

  test "invalid with duplicate fields with same ordering as another template" do
    metadata_template = MetadataTemplate.new(name: "duplicate test", fields: @valid_metadata_template.fields,
                                             namespace: @valid_metadata_template.namespace)
    assert_not metadata_template.valid?
    assert_not_nil metadata_template.errors[:fields]
  end

  test "invalid with duplicate name in same namespace" do
    duplicate = @valid_metadata_template.dup
    assert_not duplicate.valid?
    assert_includes duplicate.errors[:name], "has already been taken"
  end

  test "valid with same name in different namespace" do
    duplicate = @valid_metadata_template.dup
    duplicate.namespace = groups(:subgroup_one_group_three)
    assert duplicate.valid?
  end

  test "creates a metadata template through its namespace and records activity" do
    namespace = @valid_metadata_template.namespace
    attributes = { name: "Created through namespace", fields: [ "field1" ] }

    template = assert_difference -> { MetadataTemplate.count } => 1, -> { namespace.activities.count } => 1 do
      namespace.create_metadata_template(attributes, created_by: @user)
    end

    assert_equal namespace, template.namespace
    assert_equal @user, template.created_by
    assert_predicate template, :persisted?
  end

  test "updates a metadata template and records activity" do
    namespace = @valid_metadata_template.namespace

    assert_difference -> { namespace.activities.count } do
      assert @valid_metadata_template.update_metadata_template(
        { name: "Updated through model" }, updated_by: @user
      )
    end

    assert_equal "Updated through model", @valid_metadata_template.reload.name
  end

  test "destroys a metadata template and records activity" do
    namespace = @valid_metadata_template.namespace

    assert_difference -> { namespace.activities.count } do
      @valid_metadata_template.destroy_metadata_template(destroyed_by: @user)
    end

    assert_predicate @valid_metadata_template, :deleted?
  end

  test "does not create an invalid metadata template or record activity" do
    namespace = @valid_metadata_template.namespace

    template = assert_no_difference [ -> { MetadataTemplate.count }, -> { namespace.activities.count } ] do
      namespace.create_metadata_template({ name: "", fields: [ "field1" ] }, created_by: @user)
    end

    assert_not_predicate template, :persisted?
  end

  test "failed update does not record activity" do
    namespace = @valid_metadata_template.namespace

    assert_no_difference -> { namespace.activities.count } do
      assert_not @valid_metadata_template.update_metadata_template({ name: nil }, updated_by: @user)
    end
  end

  test "failed destroy does not record activity" do
    namespace = @valid_metadata_template.namespace
    # MetadataTemplate has no destroy callbacks that can abort, so a soft delete can't fail without a stub.
    @valid_metadata_template.stubs(:destroy).returns(false)

    assert_no_difference -> { namespace.activities.count } do
      assert_equal @valid_metadata_template, @valid_metadata_template.destroy_metadata_template(destroyed_by: @user)
    end
    assert_not_predicate @valid_metadata_template, :deleted?
  end

  test "records activity with a key for the namespace type" do
    group_template = metadata_templates(:valid_group_metadata_template)

    group_activity = group_template.record_activity(:update, @user)
    project_activity = @valid_metadata_template.record_activity(:update, @user)

    assert_equal "group.metadata_template.update", group_activity.key
    assert_equal "namespaces_project_namespace.metadata_template.update", project_activity.key
    assert_equal({ template_id: group_template.id, template_name: group_template.name,
                   namespace_id: group_template.namespace_id, action: "metadata_template_update" },
                 group_activity.parameters)
  end

  test "ransack filters by allow-listed attributes and associations" do
    result = MetadataTemplate.ransack(name_eq: @valid_metadata_template.name,
                                      namespace_name_eq: @valid_metadata_template.namespace.name,
                                      created_by_email_eq: @valid_metadata_template.created_by.email).result

    assert_equal [ @valid_metadata_template ], result.to_a
  end

  test "only group and project namespaces can have metadata templates" do
    template = MetadataTemplate.new(name: "user template", fields: [ "field1" ], created_by: @user,
                                    namespace: namespaces_user_namespaces(:john_doe_namespace))

    assert_not template.valid?
    assert_includes template.errors.messages.values.flatten, "namespace cannot have metadata templates"
  end

  test ".format_json_error formats known schema errors" do
    prefix = "activerecord.errors.models.metadata_template.attributes.fields"

    assert_equal I18n.t("#{prefix}.min_items", min: 1),
                 MetadataTemplate.format_json_error({ "type" => "minItems", "schema" => { "minItems" => 1 } })
    assert_equal I18n.t("#{prefix}.unique_items"), MetadataTemplate.format_json_error({ "type" => "uniqueItems" })
    assert_equal I18n.t("#{prefix}.min_length", min: 1),
                 MetadataTemplate.format_json_error({ "type" => "minLength", "schema" => { "minLength" => 1 } })
  end

  test ".format_json_error falls back to error details, message, then a generic message" do
    prefix = "activerecord.errors.models.metadata_template.attributes.fields"

    assert_equal "the details", MetadataTemplate.format_json_error({ "type" => "other", "details" => "the details" })
    assert_equal "the message", MetadataTemplate.format_json_error({ "type" => "other", "message" => "the message" })
    assert_equal I18n.t("#{prefix}.invalid", error_type: "other"), MetadataTemplate.format_json_error({ "type" => "other" })
    assert_equal I18n.t("#{prefix}.invalid", error_type: "unknown"), MetadataTemplate.format_json_error({})
  end

  test "invalid with duplicate field names" do
    @valid_metadata_template.fields = %w[field1 field1]

    assert_not @valid_metadata_template.valid?
    assert_includes @valid_metadata_template.errors[:fields],
                    I18n.t("activerecord.errors.models.metadata_template.attributes.fields.unique_items")
  end

  test "description length validation" do
    @valid_metadata_template.description = "a" * 1001
    assert_not @valid_metadata_template.valid?
  end

  test "invalid with more than 150 fields" do
    @valid_metadata_template.fields = (1..151).map { |i| "field_#{i}" }
    assert_not @valid_metadata_template.valid?
    expected_error = I18n.t("activerecord.errors.models.metadata_template.attributes.fields.max_items", max: 150)
    assert_includes @valid_metadata_template.errors[:fields], expected_error
  end

  # Association Tests
  test "belongs to namespace" do
    assert_respond_to @valid_metadata_template, :namespace
    assert_instance_of Namespaces::ProjectNamespace, @valid_metadata_template.namespace
  end

  test "belongs to created_by user" do
    assert_respond_to @valid_metadata_template, :created_by
    assert_instance_of User, @valid_metadata_template.created_by
  end

  test "has many metadata fields" do
    assert_respond_to @valid_metadata_template, :fields
    assert_kind_of Array, @valid_metadata_template.fields
  end

  # Soft Delete Tests
  test "soft deletes record" do
    @valid_metadata_template.destroy
    assert_not_nil @valid_metadata_template.deleted_at
    assert_not MetadataTemplate.find_by(id: @valid_metadata_template.id)
    assert MetadataTemplate.with_deleted.find_by(id: @valid_metadata_template.id)
  end

  # Activity Tracking Tests
  test "tracks history changes" do
    @valid_metadata_template.create_logidze_snapshot!

    assert_equal 1, @valid_metadata_template.log_data.version
    assert_equal 1, @valid_metadata_template.log_data.size

    assert_changes -> { @valid_metadata_template.name }, to: "Updated Name" do
      @valid_metadata_template.update(name: "Updated Name")
    end

    @valid_metadata_template.create_logidze_snapshot!

    assert_equal 2, @valid_metadata_template.log_data.version
    assert_equal 2, @valid_metadata_template.log_data.size
  end
end

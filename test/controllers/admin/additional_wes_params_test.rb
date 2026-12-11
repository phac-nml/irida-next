# frozen_string_literal: true

require "test_helper"

module Admin
  class AdditionalWesParamsTest < ActionDispatch::IntegrationTest
    setup do
      sign_in users(:system_user)
      ApplicationSetting.delete_all
      ApplicationSetting.create_from_defaults
    end

    teardown do
      ApplicationSetting.delete_all
      ApplicationSetting.create_from_defaults
    end

    test "system user can view the additional WES params page" do
      get admin_additional_wes_params_path

      assert_response :success
      assert_includes response.body, I18n.t("active_admin.additional_wes_params.title")
      assert_includes response.body, I18n.t("active_admin.additional_wes_params.field_label")
      assert_select "textarea#additional_wes_params"
      assert_no_match(/translation missing/i, response.body)
    end

    test "saving valid JSON persists the additional WES params" do
      definition = {
        "compute_queue" => {
          "type" => "string",
          "title" => "Compute queue",
          "enum" => %w[onprem azure],
          "default" => "onprem",
          "required" => true
        }
      }

      patch admin_additional_wes_params_update_path,
            params: { additional_wes_params: definition.to_json }

      assert_redirected_to admin_additional_wes_params_path
      assert_equal I18n.t("active_admin.additional_wes_params.flash.success"), flash[:notice]
      assert_equal definition, ApplicationSetting.current.additional_wes_params
    end

    test "saving invalid JSON shows a parse error and does not persist" do
      patch admin_additional_wes_params_update_path,
            params: { additional_wes_params: "{ not json }" }

      assert_redirected_to admin_additional_wes_params_path
      assert_equal I18n.t("active_admin.additional_wes_params.flash.error"), flash[:alert]
      assert_equal({}, ApplicationSetting.current.additional_wes_params)

      follow_redirect!
      assert_includes response.body, I18n.t("active_admin.additional_wes_params.errors_title")
    end

    test "saving a schema-invalid definition shows errors and does not persist" do
      patch admin_additional_wes_params_update_path,
            params: { additional_wes_params: { "compute_queue" => { "type" => "object" } }.to_json }

      assert_redirected_to admin_additional_wes_params_path
      assert_equal I18n.t("active_admin.additional_wes_params.flash.error"), flash[:alert]
      assert_equal({}, ApplicationSetting.current.additional_wes_params)
    end

    test "saving a reserved key shows errors and does not persist" do
      patch admin_additional_wes_params_update_path,
            params: { additional_wes_params: { "createdBy" => { "type" => "string" } }.to_json }

      assert_redirected_to admin_additional_wes_params_path
      assert_equal I18n.t("active_admin.additional_wes_params.flash.error"), flash[:alert]
      assert_equal({}, ApplicationSetting.current.additional_wes_params)
    end
  end
end

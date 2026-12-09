# frozen_string_literal: true

ActiveAdmin.register_page "Additional WES Params" do # rubocop:disable Metrics/BlockLength
  menu priority: 25, label: proc { I18n.t("active_admin.additional_wes_params.title") }

  content title: proc { I18n.t("active_admin.additional_wes_params.title") } do # rubocop:disable Metrics/BlockLength
    setting = ApplicationSetting.current
    submitted = flash[:additional_wes_params_input]
    json_value = submitted || JSON.pretty_generate(setting&.additional_wes_params || {})
    errors = Array(flash[:additional_wes_params_errors])

    para I18n.t("active_admin.additional_wes_params.description"),
         class: "mb-4 text-sm text-gray-600 dark:text-gray-400"

    if errors.any?
      div class: "mb-4 rounded-md border border-red-300 bg-red-50 p-4 dark:border-red-700 dark:bg-red-900" do
        para I18n.t("active_admin.additional_wes_params.errors_title"),
             class: "font-semibold text-red-800 dark:text-red-200"
        ul class: "mt-2 list-disc pl-5 text-sm text-red-700 dark:text-red-300" do
          errors.each { |message| li message }
        end
      end
    end

    form action: admin_additional_wes_params_update_path, method: "post" do
      input type: "hidden", name: "_method", value: "patch"
      input type: "hidden", name: "authenticity_token", value: form_authenticity_token

      label I18n.t("active_admin.additional_wes_params.field_label"),
            for: "additional_wes_params",
            class: "block text-sm font-medium text-gray-900 dark:text-gray-100"

      para I18n.t("active_admin.additional_wes_params.field_hint"),
           class: "mb-2 text-sm text-gray-500 dark:text-gray-400"

      textarea json_value,
               id: "additional_wes_params",
               name: "additional_wes_params",
               rows: 20,
               spellcheck: "false",
               class: "block w-full rounded-lg border border-gray-300 bg-gray-50 p-2.5 font-mono text-sm " \
                      "text-gray-900 dark:border-gray-600 dark:bg-gray-700 dark:text-white"

      div class: "mt-4" do
        input type: "submit",
              value: I18n.t("active_admin.additional_wes_params.save"),
              class: "action-item-button"
      end
    end
  end

  page_action :update, method: :patch do
    setting = ApplicationSetting.current || ApplicationSetting.create_from_defaults
    submitted = params[:additional_wes_params].to_s

    begin
      setting.additional_wes_params = JSON.parse(submitted)
    rescue JSON::ParserError => e
      flash[:additional_wes_params_input] = submitted
      flash[:additional_wes_params_errors] =
        [ I18n.t("active_admin.additional_wes_params.flash.parse_error", message: e.message) ]
      redirect_to admin_additional_wes_params_path,
                  alert: I18n.t("active_admin.additional_wes_params.flash.error")
      next
    end

    if setting.save
      redirect_to admin_additional_wes_params_path,
                  notice: I18n.t("active_admin.additional_wes_params.flash.success")
    else
      flash[:additional_wes_params_input] = submitted
      flash[:additional_wes_params_errors] = setting.errors.full_messages
      redirect_to admin_additional_wes_params_path,
                  alert: I18n.t("active_admin.additional_wes_params.flash.error")
    end
  end
end

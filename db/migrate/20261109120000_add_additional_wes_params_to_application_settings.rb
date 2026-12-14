# frozen_string_literal: true

# Adds a jsonb column to application_settings that stores admin-defined additional
# WES params (validated against config/schemas/additional_wes_params.json).
class AddAdditionalWesParamsToApplicationSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :application_settings, :additional_wes_params, :jsonb, default: {}, null: false
  end
end

# frozen_string_literal: true

# Initializer to provide `system` (metrics) access to users retrieved from credentials
Rails.application.config.after_initialize do
  User.sync_system_account_access! if defined?(Rails::Server)
end

# frozen_string_literal: true

module SystemAccountsHelper
  SystemAccountsConfig = Struct.new(:user_emails)

  def stub_system_accounts(user_emails)
    Rails.application.credentials.stubs(:system_accounts).returns(SystemAccountsConfig.new(user_emails))
  end
end

# frozen_string_literal: true

require "test_helper"

class RegistrationTest < ActionDispatch::IntegrationTest
  include SystemAccountsHelper

  setup do
    @settings = Irida::CurrentSettings.current_application_settings
    @original_signup_enabled = @settings.signup_enabled
    @original_password_authentication_enabled = @settings.password_authentication_enabled

    @settings.update!(signup_enabled: true, password_authentication_enabled: true)
  end

  teardown do
    @settings.update!(
      signup_enabled: @original_signup_enabled,
      password_authentication_enabled: @original_password_authentication_enabled
    )
  end

  test "promotes a newly registered user to a system account when their email is configured" do
    email = "new.system.account@localhost"
    stub_system_accounts([ email ])

    assert_difference "User.count" do
      post user_registration_path, params: {
        user: {
          email:,
          password: "password1",
          password_confirmation: "password1",
          first_name: "New",
          last_name: "System",
          locale: "en"
        }
      }
    end

    assert User.find_by!(email:).system
  end
end

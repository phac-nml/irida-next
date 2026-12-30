# frozen_string_literal: true

require "omniauth_integration_test_case"

class OmniauthCallbacksDeveloperTest < OmniauthIntegrationTestCase
  include SystemAccountsHelper

  test "get first user or create" do
    valid_developer_login_setup
    assert_difference "User.count" do
      get "/users/auth/developer/callback"
    end

    assert session.key? "warden.user.user.key"
    assert_equal session["warden.user.user.key"][0][0], User.last.id
    assert_predicate User.last.encrypted_password, :blank?
    assert_redirected_to root_path
  end

  test "invalid get first user or create" do
    invalid_developer_login_setup
    assert_no_changes "User.count" do
      get "/users/auth/developer/callback"
    end

    assert_equal :invalid_credentials, request.env["omniauth.error.type"]
    assert_not session.key? "warden.user.user.key"
    assert_redirected_to new_user_session_path
  end

  test "promotes the user to a system account when their email is configured on sign in" do
    valid_developer_login_setup
    stub_system_accounts([ OmniauthDeveloperHelper::RESPONSE[:info][:email] ])

    get "/users/auth/developer/callback"

    assert User.last.system
  end

  test "demotes the user from a system account when their email is no longer configured on sign in" do
    existing_user = User.create!(
      provider: "developer",
      uid: OmniauthDeveloperHelper::RESPONSE[:uid],
      email: OmniauthDeveloperHelper::RESPONSE[:info][:email],
      first_name: "Jeff",
      last_name: "Thiessen",
      password: "password1",
      system: true
    )
    valid_developer_login_setup
    stub_system_accounts([])

    assert_no_difference "User.count" do
      get "/users/auth/developer/callback"
    end

    assert_not existing_user.reload.system
  end

  test "new user created via developer auth is automatically confirmed" do
    valid_developer_login_setup
    assert_no_emails do
      assert_difference "User.count" do
        get "/users/auth/developer/callback"
      end
    end

    user = User.last
    assert user.confirmed?
    assert user.active_for_authentication?
  end
end

class OmniauthCallbacksAzureTest < OmniauthIntegrationTestCase
  test "get first user or create" do
    valid_azure_login_setup
    assert_difference "User.count" do
      get "/users/auth/entra_id/callback"
    end

    assert session.key? "warden.user.user.key"
    assert_equal session["warden.user.user.key"][0][0], User.last.id
    assert_redirected_to root_path
  end

  test "invalid get first user or create" do
    invalid_azure_login_setup
    assert_no_changes "User.count" do
      get "/users/auth/entra_id/callback"
    end

    assert_equal :invalid_credentials, request.env["omniauth.error.type"]
    assert_not session.key? "warden.user.user.key"
    assert_redirected_to new_user_session_path
  end

  test "new user created via Entra ID auth is automatically confirmed" do
    valid_azure_login_setup
    assert_no_emails do
      assert_difference "User.count" do
        get "/users/auth/entra_id/callback"
      end
    end

    user = User.last
    assert user.confirmed?
    assert user.active_for_authentication?
  end
end

class OmniauthCallbacksSamlTest < OmniauthIntegrationTestCase
  test "get first user or create" do
    valid_saml_login_setup
    assert_difference "User.count" do
      get "/users/auth/saml/callback"
    end

    assert session.key? "warden.user.user.key"
    assert_equal session["warden.user.user.key"][0][0], User.last.id
    assert_redirected_to root_path
  end

  test "invalid get first user or create" do
    invalid_saml_login_setup
    assert_no_changes "User.count" do
      get "/users/auth/saml/callback"
    end

    assert_equal :invalid_credentials, request.env["omniauth.error.type"]
    assert_not session.key? "warden.user.user.key"
    assert_redirected_to new_user_session_path
  end

  test "new user created via SAML auth is automatically confirmed" do
    valid_saml_login_setup
    assert_no_emails do
      assert_difference "User.count" do
        get "/users/auth/saml/callback"
      end
    end

    user = User.last
    assert user.confirmed?
    assert user.active_for_authentication?
  end
end

# frozen_string_literal: true

require "test_helper"

class PasswordResetTest < ActionDispatch::IntegrationTest
  test "sends reset instructions to a local user" do
    assert_emails 1 do
      post user_password_path, params: { user: { email: users(:john_doe).email } }
    end

    assert_redirected_to new_user_session_path(locale: I18n.locale)
    assert_equal I18n.t("devise.passwords.send_paranoid_instructions"), flash[:notice]
  end

  test "does not send reset instructions to an SSO user but shows the generic notice" do
    assert_no_emails do
      post user_password_path, params: { user: { email: users(:jeff_doe).email } }
    end

    assert_redirected_to new_user_session_path(locale: I18n.locale)
    assert_equal I18n.t("devise.passwords.send_paranoid_instructions"), flash[:notice]
  end

  test "resets the password and signs in a local user" do
    user = users(:john_doe)
    token = user.send_reset_password_instructions

    put user_password_path, params: {
      user: { reset_password_token: token, password: "newpassword1", password_confirmation: "newpassword1" }
    }

    assert_response :see_other
    assert user.reload.valid_password?("newpassword1")
    assert session.key?("warden.user.user.key")
  end

  test "does not reset the password or sign in an SSO user with a valid token" do
    user = users(:jeff_doe)
    # Simulates a token issued before SSO users were blocked from requesting resets
    token = user.send(:set_reset_password_token)

    assert_no_changes -> { user.reload.encrypted_password } do
      put user_password_path, params: {
        user: { reset_password_token: token, password: "newpassword1", password_confirmation: "newpassword1" }
      }
    end

    assert_response :unprocessable_content
    assert_select "#user_password_error",
                  text: /#{Regexp.escape(I18n.t("activerecord.errors.models.user.attributes.password.password_login_not_allowed"))}/
    assert_not session.key?("warden.user.user.key")
  end

  test "reset endpoints are forbidden when password authentication is disabled" do
    Irida::CurrentSettings.current_application_settings.update(password_authentication_enabled: false)
    user = users(:john_doe)
    token = user.send(:set_reset_password_token)

    get new_user_password_path
    assert_response :forbidden

    assert_no_emails do
      post user_password_path, params: { user: { email: user.email } }
    end
    assert_response :forbidden

    get edit_user_password_path(reset_password_token: token)
    assert_response :forbidden

    assert_no_changes -> { user.reload.encrypted_password } do
      put user_password_path, params: {
        user: { reset_password_token: token, password: "newpassword1", password_confirmation: "newpassword1" }
      }
    end
    assert_response :forbidden
    assert_not session.key?("warden.user.user.key")
  end
end

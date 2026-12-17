# frozen_string_literal: true

require "test_helper"

class UserConfirmationsTest < ActionDispatch::IntegrationTest
  test "resend confirmation instructions form renders" do
    get new_user_confirmation_path

    assert_response :success
    assert_select "title", text: /#{Regexp.escape(I18n.t(:'devise.confirmations.new.title'))}/
    assert_select "h1", text: I18n.t(:'devise.layout.title'), count: 1
    assert_select "h2", text: I18n.t(:'devise.confirmations.new.title')
    assert_select "form[action='#{user_confirmation_path}']"
  end

  test "requesting confirmation instructions for an unconfirmed user delivers a confirmation email" do
    user = User.create!(email: "needs_confirmation@localhost", first_name: "Needs", last_name: "Confirmation",
                        password: "password123", password_confirmation: "password123")

    assert_not user.confirmed?

    assert_emails 1 do
      post user_confirmation_path, params: { user: { email: user.email } }
    end

    assert_response :redirect
  end

  test "visiting a valid confirmation link confirms the user" do
    user = User.create!(email: "needs_confirmation2@localhost", first_name: "Needs", last_name: "Confirmation",
                        password: "password123", password_confirmation: "password123")
    raw_token = user.reload.confirmation_token

    assert_not user.confirmed?
    assert_not_nil raw_token

    get user_confirmation_path(confirmation_token: raw_token)

    assert_response :redirect
    assert user.reload.confirmed?
  end

  test "visiting the confirmation path with an invalid token does not confirm a user" do
    user = User.create!(email: "needs_confirmation3@localhost", first_name: "Needs", last_name: "Confirmation",
                        password: "password123", password_confirmation: "password123")

    get user_confirmation_path(confirmation_token: "not-a-real-token")

    assert_not user.reload.confirmed?
  end
end

# frozen_string_literal: true

require "test_helper"
require Rails.root.join("db/migrate/20261217160050_backfill_confirmed_at_for_user_accounts")

class BackfillConfirmedAtForUserAccountsTest < ActiveSupport::TestCase
  setup do
    # Create a pre-existing user with confirmed_at: nil (simulating a user
    # created before :confirmable was enabled)
    @unconfirmed_user = User.create!(
      email: "preexisting@example.com",
      password: "password123",
      password_confirmation: "password123",
      first_name: "Pre",
      last_name: "Existing",
      locale: "en"
    )
    @unconfirmed_user.update_column(:confirmed_at, nil)

    # Create a bot account with confirmed_at: nil
    @unconfirmed_bot = User.create!(
      email: "bot@example.com",
      password: "password123",
      password_confirmation: "password123",
      first_name: "Bot",
      last_name: "Account",
      locale: "en",
      user_type: :project_bot
    )
    @unconfirmed_bot.update_column(:confirmed_at, nil)
  end

  test "confirms all users with nil confirmed_at" do
    assert_nil @unconfirmed_user.reload.confirmed_at
    assert_nil @unconfirmed_bot.reload.confirmed_at

    BackfillConfirmedAtForUserAccounts.new.up

    assert_not_nil @unconfirmed_user.reload.confirmed_at
    assert_not_nil @unconfirmed_bot.reload.confirmed_at
  end

  test "pre-existing human user is confirmed and can sign in" do
    @unconfirmed_user.update_column(:confirmed_at, nil)

    BackfillConfirmedAtForUserAccounts.new.up

    # Reload and check that the user is confirmed and active for authentication
    @unconfirmed_user.reload
    assert_not_nil @unconfirmed_user.confirmed_at
    assert @unconfirmed_user.active_for_authentication?
  end

  test "pre-existing bot account is confirmed and can sign in" do
    @unconfirmed_bot.update_column(:confirmed_at, nil)

    BackfillConfirmedAtForUserAccounts.new.up

    @unconfirmed_bot.reload
    assert_not_nil @unconfirmed_bot.confirmed_at
    assert @unconfirmed_bot.active_for_authentication?
  end

  test "already confirmed users retain their confirmed_at timestamp" do
    already_confirmed = users(:john_doe)
    original_confirmed_at = already_confirmed.confirmed_at
    assert_not_nil original_confirmed_at, "Test setup: john_doe should be confirmed"

    BackfillConfirmedAtForUserAccounts.new.up

    # Confirmed time should not change
    assert_equal original_confirmed_at, already_confirmed.reload.confirmed_at
  end
end

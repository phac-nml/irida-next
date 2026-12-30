# frozen_string_literal: true

require "test_helper"

class UserTest < ActiveSupport::TestCase
  include SystemAccountsHelper

  def setup
    @user = users(:john_doe)
  end

  test "valid user" do
    assert @user.valid?
  end

  test "invalid without email" do
    @user.email = nil
    assert_not @user.valid?
    assert_not_nil @user.errors[:email]
  end

  test "should update namespace when email changes" do
    @user.email = "john.doe@example.com"
    namespace_path_before = @user.namespace.path
    namespace_name_before = @user.namespace.name
    assert @user.save
    assert_not_equal namespace_path_before, @user.namespace.path
    assert_not_equal namespace_name_before, @user.namespace.name
  end

  test "#personal_access_tokens" do
    assert_equal 6, @user.personal_access_tokens.size
  end

  test "#destroy removes dependant user namespace, and projects" do
    projects_count = @user.namespace.project_namespaces.count
    assert_difference(
      -> { User.count } => -1,
      -> { Namespaces::ProjectNamespace.count } => (projects_count * -1),
      -> { Project.count } => (projects_count * -1)
    ) do
      @user.destroy
    end
  end

  test "username" do
    assert_equal "john.doe", @user.username
  end

  test "ensure_namespace with valid user with namespace" do
    assert_equal "john.doe@localhost", @user.send(:ensure_namespace)
  end

  test "invalid email should not add namespace errors" do
    @user.email = "not-an-email"

    assert_not @user.valid?
    assert @user.errors.include?(:email)
    assert_not @user.errors.include?(:namespace_name)
    assert_not @user.errors.include?(:namespace_path)
  end

  test "ensure_namespace with bot" do
    bot_user = users(:project1_automation_bot)
    assert_nil bot_user.namespace
    assert_no_changes -> { bot_user.namespace } do
      bot_user.save
    end
  end

  test "new bot accounts are automatically confirmed so they can authenticate" do
    bot = User.new(email: "new_bot@iridanext.com", first_name: "New", last_name: "Bot",
                   user_type: User.user_types[:project_bot])

    assert_not bot.confirmed?

    assert_no_emails do
      assert bot.save
    end
    assert bot.confirmed?
    assert bot.active_for_authentication?
  end

  test "an already-persisted unconfirmed bot account becomes confirmed on its next save" do
    bot = User.new(email: "legacy_bot@iridanext.com", first_name: "Legacy", last_name: "Bot",
                   user_type: User.user_types[:project_bot])
    # Simulate a bot created before the skip_confirmation_for_bots callback existed by
    # persisting without running validations (and therefore without the callback).
    bot.save(validate: false)

    assert_not bot.confirmed?

    assert_no_emails do
      assert bot.update(last_name: "Bot Renamed")
    end
    assert bot.confirmed?
  end

  test "new human accounts are not automatically confirmed" do
    human = User.new(email: "new_human@localhost", first_name: "New", last_name: "Human",
                     password: "password123", password_confirmation: "password123")

    assert_emails 1 do
      assert human.save
    end
    assert_not human.confirmed?
  end

  test "ensure_namespace with new user with no namespace" do
    user = User.new(email: "new_user@email.com")
    assert_nil user.namespace
    user.save

    assert_equal "new_user_at_email.com", user.namespace.path
    assert_equal "new_user@email.com", user.namespace.name
  end

  test "skipping password_required?" do
    new_user = User.new
    new_user.skip_password_validation = true

    password_required = new_user.send(:password_required?)

    assert_not password_required
  end

  test "SSO user does not require a password and is valid without one" do
    sso_user = User.new(email: "sso.user@localhost", first_name: "Sso", last_name: "User", provider: "developer",
                        uid: "sso.user@localhost")

    assert sso_user.valid?
    assert_not sso_user.send(:password_required?)
  end

  test "SSO user password is never valid even with a stored password" do
    sso_user = users(:jeff_doe)

    assert_not sso_user.password_login_allowed?
    assert_not sso_user.valid_password?("password1")
  end

  test "local user can request password reset instructions" do
    token = nil

    assert_emails 1 do
      token = @user.send_reset_password_instructions
    end

    assert_predicate token, :present?
  end

  test "SSO user cannot request password reset instructions" do
    sso_user = users(:jeff_doe)

    assert_no_emails do
      assert_nil sso_user.send_reset_password_instructions
    end
  end

  test "local user can reset their password" do
    assert @user.reset_password("newpassword1", "newpassword1")
    assert @user.reload.valid_password?("newpassword1")
  end

  test "SSO user cannot reset their password" do
    sso_user = users(:jeff_doe)

    assert_not sso_user.reset_password("newpassword1", "newpassword1")
    assert_equal :password_login_not_allowed, sso_user.errors.details[:password].first[:error]
  end

  test "update password" do
    params = { password: "new_password", password_confirmation: "new_password",
               current_password: "password1" }

    assert @user.update_password_with_password(params)
  end

  test "unable to update password with wrong password_confirmation" do
    params = { password: "new_password", password_confirmation: "invalid_confirmation",
               current_password: "password1" }

    assert_not @user.update_password_with_password(params)
    assert_equal "Password confirmation doesn't match password", @user.errors.full_messages.to_sentence
  end

  test "unable to update password with blank password" do
    params = { password: " ", password_confirmation: " ",
               current_password: "password1" }

    assert_not @user.update_password_with_password(params)
    assert_equal "Password can't be blank", @user.errors.full_messages.to_sentence
  end

  test "unable to update password with wrong password" do
    params = { password: "new_password", password_confirmation: "new_password",
               current_password: "wrong_password" }

    assert_not @user.update_password_with_password(params)
    assert_equal "Current password is invalid", @user.errors.full_messages.to_sentence
  end

  test "unable to update password with blank current password" do
    params = { password: "new_password", password_confirmation: "new_password", current_password: "" }

    assert_not @user.update_password_with_password(params)
    assert_equal "Current password can't be blank", @user.errors.full_messages.to_sentence
  end

  test "from_omniauth creates a user with provider specific names for each supported provider" do
    %w[developer saml entra_id].each do |provider|
      auth = omniauth_hash(provider:, uid: "#{provider}-uid", email: "#{provider}.user@localhost")

      user = User.from_omniauth(auth, locale: :fr)

      assert user.persisted?, "expected #{provider} user to be saved"
      assert_equal [ "#{provider}.user@localhost", "First #{provider}", "Last #{provider}", "fr" ],
                   [ user.email, user.first_name, user.last_name, user.locale ]
      assert_empty user.encrypted_password
      assert_equal "#{provider}.user_at_localhost", user.namespace.path
    end
  end

  test "from_omniauth does not add a local password to an existing user" do
    existing = User.from_omniauth(omniauth_hash(provider: "saml", uid: "existing-uid", email: "old@localhost"))
    assert_empty existing.encrypted_password

    user = User.from_omniauth(omniauth_hash(provider: "saml", uid: "existing-uid", email: "new@localhost"),
                              locale: :fr)

    assert_equal existing, user
    assert_equal [ "new@localhost", "fr" ], [ user.reload.email, user.locale ]
    assert_empty user.encrypted_password
  end

  test "from_omniauth does not map names for unknown providers" do
    user = User.from_omniauth(omniauth_hash(provider: "unknown", uid: "unknown-uid", email: "unknown@localhost"))

    assert_not user.persisted?
    assert_nil user.first_name
    assert user.errors.include?(:first_name)
  end

  test "ransack filters and sorts by allow-listed attributes only" do
    assert_equal [ users(:jane_doe) ], User.ransack(first_name_eq: "Jane", last_name_eq: "Doe").result.to_a
    assert_equal User.where(last_name: "Doe").order(:email).to_a,
                 User.ransack(last_name_eq: "Doe", s: "email asc").result.to_a
    assert_equal User.count, User.ransack(namespace_name_cont: "jane").result.count,
                 "conditions on associations are ignored"
  end

  test "full_name should combine the users first and last names" do
    assert_equal "#{@user.first_name} #{@user.last_name}", @user.full_name
  end

  test "sync_system_account_access! does nothing when system_accounts credentials are not configured" do
    Rails.application.credentials.stubs(:system_accounts).returns(nil)
    @user.update!(system: false)

    User.sync_system_account_access!(@user)

    assert_not @user.reload.system
  end

  test "sync_system_account_access! treats a missing user_emails key as an empty list" do
    Rails.application.credentials.stubs(:system_accounts).returns(SystemAccountsHelper::SystemAccountsConfig.new(nil))
    @user.update!(system: true)

    User.sync_system_account_access!(@user)

    assert_not @user.reload.system
  end

  test "sync_system_account_access! raises a clear error when system_accounts is not a hash" do
    Rails.application.credentials.stubs(:system_accounts).returns("not-a-hash")

    assert_raises(ArgumentError) { User.sync_system_account_access!(@user) }
  end

  test "sync_system_account_access! raises a clear error when user_emails is not a list" do
    stub_system_accounts("not-a-list")

    assert_raises(ArgumentError) { User.sync_system_account_access!(@user) }
  end

  test "sync_system_account_access! promotes a single user whose email matches case-insensitively" do
    stub_system_accounts([ @user.email.upcase ])
    @user.update!(system: false)

    User.sync_system_account_access!(@user)

    assert @user.reload.system
  end

  test "sync_system_account_access! does not demote a single user whose email matches case-insensitively" do
    stub_system_accounts([ @user.email.upcase ])
    @user.update!(system: true)

    User.sync_system_account_access!(@user)

    assert @user.reload.system
  end

  test "sync_system_account_access! promotes/demotes all users whose emails match case-insensitively" do
    other_user = users(:jane_doe)
    @user.update!(system: false)
    other_user.update!(system: true)
    stub_system_accounts([ @user.email.upcase ])

    User.sync_system_account_access!

    assert @user.reload.system
    assert_not other_user.reload.system
  end

  test "sync_system_account_access! promotes a single user whose email is configured" do
    stub_system_accounts([ @user.email ])
    @user.update!(system: false)

    User.sync_system_account_access!(@user)

    assert @user.reload.system
  end

  test "sync_system_account_access! demotes a single user whose email is no longer configured" do
    stub_system_accounts([])
    @user.update!(system: true)

    User.sync_system_account_access!(@user)

    assert_not @user.reload.system
  end

  test "sync_system_account_access! leaves a single user unchanged when already in sync" do
    stub_system_accounts([ @user.email ])
    @user.update!(system: true)

    assert_no_changes -> { @user.reload.updated_at } do
      User.sync_system_account_access!(@user)
    end
  end

  test "sync_system_account_access! reconciles all users when no user is given" do
    other_user = users(:jane_doe)
    @user.update!(system: false)
    other_user.update!(system: true)
    stub_system_accounts([ @user.email ])

    User.sync_system_account_access!

    assert @user.reload.system
    assert_not other_user.reload.system
  end

  test "sync_system_account_access! promotes and demotes multiple users simultaneously" do
    promoted_user1 = @user
    promoted_user2 = users(:jane_doe)
    demoted_user1 = users(:jean_doe)
    demoted_user2 = users(:james_doe)

    promoted_user1.update!(system: false)
    promoted_user2.update!(system: false)
    demoted_user1.update!(system: true)
    demoted_user2.update!(system: true)
    stub_system_accounts([ promoted_user1.email, promoted_user2.email ])

    User.sync_system_account_access!

    assert promoted_user1.reload.system
    assert promoted_user2.reload.system
    assert_not demoted_user1.reload.system
    assert_not demoted_user2.reload.system
  end

  private

  def omniauth_hash(provider:, uid:, email:)
    OmniAuth::AuthHash.new(provider:, uid:,
                           info: { email:, first_name: "First #{provider}", last_name: "Last #{provider}" })
  end
end

# frozen_string_literal: true

require "test_helper"

class NamespaceBotTest < ActiveSupport::TestCase
  def setup
    @user = users(:john_doe)
    @user_project_bot = users(:user_bot_account21)
    @project = projects(:project1)
    @namespace = @project.namespace
    @group = groups(:group_one)
    @project_bot_type = User.user_types[:project_bot]
    @project_automation_bot_type = User.user_types[:project_automation_bot]
    @group_bot_type = User.user_types[:group_bot]
  end

  test "valid namespace bot" do
    namespace_bot = NamespaceBot.new(user: @user_project_bot, namespace: @namespace)
    assert namespace_bot.save
    assert namespace_bot.valid?
  end

  test "human user cannot be set as a bot for a namespace" do
    namespace_bot = NamespaceBot.new(user: @user, namespace: @namespace)
    assert_not namespace_bot.save
  end

  test "destroying a namespace bot should destroy the underlying bot user" do
    namespace_bot = namespace_bots(:project1_bot0)

    assert_not NamespaceBot.only_deleted.include?(namespace_bot)

    assert_difference(
      -> { NamespaceBot.count } => -1,
      -> { User.count } => -1,
      -> { PersonalAccessToken.count } => -3,
      -> { Member.count } => -1
    ) do
      namespace_bot.destroy
    end

    assert NamespaceBot.only_deleted.include?(namespace_bot)
  end

  test "validate_bot_user_type" do
    valid_namespace_bot = namespace_bots(:project1_bot0)
    assert_not valid_namespace_bot.errors.full_messages.any?

    valid_namespace_bot.validate_bot_user_type
    assert_not valid_namespace_bot.errors.full_messages.any?

    invalid_user_bot = namespace_bots(:invalid_user_bot)
    assert_not invalid_user_bot.errors.full_messages.any?

    invalid_user_bot.validate_bot_user_type
    assert invalid_user_bot.errors.full_messages.any?
  end

  test "create_namespace_bot creates a new project bot account" do
    valid_attributes = {
      user_attributes: {
        members_attributes: {
          '0': { access_level: Member::AccessLevel::UPLOADER }
        },
        personal_access_tokens_attributes: [
          { name: "Uploader", scopes: %w[read_api api] }
        ]
      }
    }

    assert_difference -> { User.count } => 1, -> { PersonalAccessToken.count } => 1, -> { Member.count } => 1 do
      bot_account = NamespaceBot.create_namespace_bot(namespace: @namespace, bot_type: @project_bot_type,
                                            attributes: valid_attributes, created_by: @user)

      assert bot_account.persisted?
      assert_equal "project_bot", bot_account.user.user_type
    end
  end

  test "create_namespace_bot creates a new group bot account" do
    valid_attributes = {
      user_attributes: {
        members_attributes: {
          '0': { access_level: Member::AccessLevel::UPLOADER }
        },
        personal_access_tokens_attributes: [
          { name: "Uploader", scopes: %w[read_api api] }
        ]
      }
    }

    assert_difference -> { User.count } => 1, -> { PersonalAccessToken.count } => 1, -> { Member.count } => 1 do
      bot_account = NamespaceBot.create_namespace_bot(namespace: @group, bot_type: @group_bot_type,
                                            attributes: valid_attributes, created_by: @user)

      assert bot_account.persisted?
      assert_equal "group_bot", bot_account.user.user_type
    end
  end

  test "create_namespace_bot does not persist when token name is missing" do
    invalid_attributes = {
      user_attributes: {
        members_attributes: {
          '0': { access_level: Member::AccessLevel::UPLOADER }
        },
        personal_access_tokens_attributes: [
          { scopes: %w[read_api api] }
        ]
      }
    }

    assert_no_difference [ "User.count", "PersonalAccessToken.count", "Member.count" ] do
      bot_account = NamespaceBot.create_namespace_bot(namespace: @namespace, bot_type: @project_bot_type,
                                            attributes: invalid_attributes, created_by: @user)

      assert bot_account.user.personal_access_tokens[0].errors.added?(:name, :blank)
    end
  end

  test "create_namespace_bot does not persist when access level is missing" do
    invalid_attributes = {
      user_attributes: {
        personal_access_tokens_attributes: [
          { name: "newtoken", scopes: %w[read_api api] }
        ]
      }
    }

    assert_no_difference [ "User.count", "PersonalAccessToken.count", "Member.count" ] do
      bot_account = NamespaceBot.create_namespace_bot(namespace: @namespace, bot_type: @project_bot_type,
                                            attributes: invalid_attributes, created_by: @user)

      assert bot_account.user.members[0].errors.added?(:access_level, :blank)
    end
  end

  test "create_namespace_bot does not create personal access tokens for automation bots" do
    valid_attributes = {
      user_attributes: {
        members_attributes: {
          '0': { access_level: Member::AccessLevel::UPLOADER }
        }
      }
    }

    assert_difference -> { User.count } => 1, -> { PersonalAccessToken.count } => 0, -> { Member.count } => 1 do
      NamespaceBot.create_namespace_bot(namespace: @namespace, bot_type: @project_automation_bot_type,
                             attributes: valid_attributes, created_by: @user)
    end
  end

  test "remove_namespace_bot destroys the namespace bot" do
    namespace_bot = namespace_bots(:project1_bot0)

    assert_not NamespaceBot.only_deleted.include?(namespace_bot)

    assert_difference(
      -> { NamespaceBot.count } => -1,
      -> { User.count } => -1,
      -> { PersonalAccessToken.count } => -3,
      -> { Member.count } => -1
    ) do
      namespace_bot.remove_namespace_bot
    end

    assert NamespaceBot.only_deleted.include?(namespace_bot)
  end
end

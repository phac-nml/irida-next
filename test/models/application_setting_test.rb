# frozen_string_literal: true

require "test_helper"

class ApplicationSettingTest < ActiveSupport::TestCase
  setup do
    ApplicationSetting.delete_all
  end

  teardown do
    ApplicationSetting.delete_all
    ApplicationSetting.create_from_defaults
  end

  test "only one instance allowed" do
    current_settings = ApplicationSetting.create_from_defaults
    assert current_settings.persisted?
    new_settings = ApplicationSetting.build_from_defaults
    assert_not new_settings.valid?
    assert_includes new_settings.errors[:base], "Only one instance of ApplicationSetting is allowed"
  end

  test "current returns the first instance" do
    ApplicationSetting.create_from_defaults
    current_settings = ApplicationSetting.current
    assert current_settings.present?
  end

  test "defaults returns the default settings" do
    defaults = ApplicationSetting.defaults
    assert_equal true, defaults[:signup_enabled]
    assert_equal true, defaults[:password_authentication_enabled]
    assert_equal 30, defaults[:cleanup_inactive_access_tokens_after_days]
    assert_equal 30, defaults[:max_data_export_size_gigabytes]
  end

  test "build_from_defaults builds a new instance with defaults" do
    settings = ApplicationSetting.build_from_defaults
    assert settings.new_record?
    assert_equal true, settings.signup_enabled
    assert_equal true, settings.password_authentication_enabled
    assert_equal 30, settings.cleanup_inactive_access_tokens_after_days
    assert_equal false, settings.require_personal_access_token_expiry
    assert_equal 365, settings.max_personal_access_token_lifetime_in_days
    assert_equal 30, settings.max_data_export_size_gigabytes
  end

  test "build_from_defaults allows overriding defaults" do
    settings = ApplicationSetting.build_from_defaults(signup_enabled: false, require_personal_access_token_expiry: true)
    assert settings.new_record?
    assert_equal false, settings.signup_enabled
    assert_equal true, settings.password_authentication_enabled
    assert_equal 30, settings.cleanup_inactive_access_tokens_after_days
    assert_equal true, settings.require_personal_access_token_expiry
    assert_equal 365, settings.max_personal_access_token_lifetime_in_days
    assert_equal 30, settings.max_data_export_size_gigabytes
  end

  test "create_from_defaults creates and saves a new instance with defaults" do
    settings = ApplicationSetting.create_from_defaults
    assert settings.persisted?
    assert_equal true, settings.signup_enabled
    assert_equal true, settings.password_authentication_enabled
    assert_equal 30, settings.cleanup_inactive_access_tokens_after_days
    assert_equal false, settings.require_personal_access_token_expiry
    assert_equal 365, settings.max_personal_access_token_lifetime_in_days
    assert_equal 30, settings.max_data_export_size_gigabytes
  end

  test "#max_data_export_size_gigabytes returns custom override from defaults" do
    settings = ApplicationSetting.build_from_defaults(max_data_export_size_gigabytes: 45)

    assert_equal 45, settings.max_data_export_size_gigabytes
  end

  test "max_data_export_size_gigabytes rejects zero values" do
    settings = ApplicationSetting.build_from_defaults(max_data_export_size_gigabytes: 0)

    assert_not settings.valid?
    assert_includes settings.errors[:max_data_export_size_gigabytes], "must be greater than 0"
  end

  test "max_data_export_size_gigabytes rejects negative values" do
    settings = ApplicationSetting.build_from_defaults(max_data_export_size_gigabytes: -1)

    assert_not settings.valid?
    assert_includes settings.errors[:max_data_export_size_gigabytes], "must be greater than 0"
  end

  test "max_data_export_size_gigabytes rejects non-whole values" do
    settings = ApplicationSetting.build_from_defaults(max_data_export_size_gigabytes: 1.5)

    assert_not settings.valid?
    assert_includes settings.errors[:max_data_export_size_gigabytes], "must be an integer"
  end

  test "#signup_enabled? returns the value of signup_enabled" do
    settings = ApplicationSetting.create_from_defaults
    assert settings.signup_enabled?
    settings.update(signup_enabled: false)
    assert_not settings.signup_enabled?
  end

  test "#allow_signup? requires both signup and password authentication to be enabled" do
    settings = ApplicationSetting.build_from_defaults

    assert settings.allow_signup?

    settings.signup_enabled = false
    assert_not settings.allow_signup?

    settings.signup_enabled = true
    settings.password_authentication_enabled = false
    assert_not settings.allow_signup?
  end

  test "#password_authentication_enabled? returns the value of password_authentication_enabled" do
    settings = ApplicationSetting.create_from_defaults
    assert settings.password_authentication_enabled?
    settings.update(password_authentication_enabled: false)
    assert_not settings.password_authentication_enabled?
  end

  test "#cleanup_inactive_access_tokens_after_days returns the value of cleanup_inactive_access_tokens_after_days" do
    settings = ApplicationSetting.create_from_defaults
    assert_equal 30, settings.cleanup_inactive_access_tokens_after_days
    settings.update(cleanup_inactive_access_tokens_after_days: 60)
    assert_equal 60, settings.cleanup_inactive_access_tokens_after_days
  end

  test "user_opt_in_features accepts valid feature configuration" do
    settings = ApplicationSetting.build_from_defaults(
      user_opt_in_features: {
        "data_grid_samples_table" => {
          "allowlist" => [ "john_doe@email.com" ]
        }
      }
    )

    assert settings.valid?
  end

  test "user_opt_in_features accepts all-user allowlist configuration" do
    settings = ApplicationSetting.build_from_defaults(
      user_opt_in_features: {
        "data_grid_samples_table" => {
          "allowlist" => "all"
        }
      }
    )

    assert settings.valid?
  end

  test "user_opt_in_features rejects invalid feature key format" do
    settings = ApplicationSetting.build_from_defaults(
      user_opt_in_features: {
        "InvalidKey" => {
          "allowlist" => "all"
        }
      }
    )

    assert_not settings.valid?
    assert settings.errors[:user_opt_in_features].any?
  end

  test "user_opt_in_features rejects invalid allowlist format" do
    settings = ApplicationSetting.build_from_defaults(
      user_opt_in_features: {
        "data_grid_samples_table" => {
          "allowlist" => ""
        }
      }
    )

    assert_not settings.valid?
    error_text = settings.errors[:user_opt_in_features].join(" ")
    assert_includes error_text, "/data_grid_samples_table/allowlist"
  end

  test "user_opt_in_features rejects display copy stored with eligibility" do
    settings = ApplicationSetting.build_from_defaults(
      user_opt_in_features: {
        "data_grid_samples_table" => {
          "allowlist" => "all",
          "name" => { "en" => "Data Grid Samples Table" }
        }
      }
    )

    assert_not settings.valid?
    error_text = settings.errors[:user_opt_in_features].join(" ")
    assert_includes error_text, "/data_grid_samples_table/name"
  end

  test "#require_personal_access_token_expiry? returns the value of require_personal_access_token_expiry" do
    settings = ApplicationSetting.create_from_defaults
    assert_not settings.require_personal_access_token_expiry?
    settings.update(require_personal_access_token_expiry: true)
    assert settings.require_personal_access_token_expiry?
  end

  test "additional_wes_params defaults to an empty hash" do
    settings = ApplicationSetting.build_from_defaults

    assert_equal({}, settings.additional_wes_params)
    assert settings.valid?
  end

  test "additional_wes_params accepts a valid field definition" do
    settings = ApplicationSetting.build_from_defaults(
      additional_wes_params: {
        "compute_queue" => {
          "type" => "string",
          "title" => "Compute queue",
          "description" => "Where this workflow execution will run.",
          "enum" => %w[onprem azure],
          "default" => "onprem",
          "required" => true,
          "pipelines" => [ "phac-nml/iridanextexample" ]
        }
      }
    )

    assert settings.valid?
  end

  test "additional_wes_params accepts multiple valid field definitions" do
    settings = ApplicationSetting.build_from_defaults(
      additional_wes_params: {
        "compute_queue" => {
          "type" => "string",
          "title" => "Compute queue",
          "enum" => %w[onprem azure],
          "default" => "onprem"
        },
        "priority" => {
          "type" => "integer",
          "title" => "Priority",
          "enum" => [ 1, 2, 3 ],
          "default" => 1
        },
        "enable_notifications" => {
          "type" => "boolean",
          "title" => "Enable notifications",
          "default" => true
        }
      }
    )

    assert settings.valid?
  end

  test "additional_wes_params rejects an enum value with the wrong type" do
    settings = ApplicationSetting.build_from_defaults(
      additional_wes_params: {
        "priority" => { "type" => "integer", "enum" => %w[1 2 3] }
      }
    )

    assert_not settings.valid?
    assert settings.errors[:additional_wes_params].any?
  end

  test "additional_wes_params rejects a default value with the wrong type" do
    settings = ApplicationSetting.build_from_defaults(
      additional_wes_params: {
        "priority" => { "type" => "integer", "default" => "1" }
      }
    )

    assert_not settings.valid?
    assert settings.errors[:additional_wes_params].any?
  end

  test "additional_wes_params accepts boolean enum shapes with custom labels" do
    settings = ApplicationSetting.build_from_defaults(
      additional_wes_params: {
        "enable_feature" => {
          "type" => "boolean",
          "enum" => [ [ "on", "true" ], [ "off", "false" ] ],
          "default" => true
        }
      }
    )

    assert settings.valid?
  end

  test "additional_wes_params rejects an unknown type" do
    settings = ApplicationSetting.build_from_defaults(
      additional_wes_params: {
        "compute_queue" => { "type" => "object" }
      }
    )

    assert_not settings.valid?
    assert settings.errors[:additional_wes_params].any?
  end

  test "additional_wes_params rejects a missing type" do
    settings = ApplicationSetting.build_from_defaults(
      additional_wes_params: {
        "compute_queue" => { "title" => "Compute queue" }
      }
    )

    assert_not settings.valid?
    assert settings.errors[:additional_wes_params].any?
  end

  test "additional_wes_params rejects unknown properties" do
    settings = ApplicationSetting.build_from_defaults(
      additional_wes_params: {
        "compute_queue" => { "type" => "string", "unexpected" => true }
      }
    )

    assert_not settings.valid?
    assert settings.errors[:additional_wes_params].any?
  end

  test "additional_wes_params rejects a non-lowercase key" do
    settings = ApplicationSetting.build_from_defaults(
      additional_wes_params: {
        "ComputeQueue" => { "type" => "string" }
      }
    )

    assert_not settings.valid?
    assert settings.errors[:additional_wes_params].any?
  end

  test "additional_wes_params rejects reserved system tag keys" do
    ApplicationSetting::RESERVED_ADDITIONAL_WES_PARAM_KEYS.each do |reserved_key|
      settings = ApplicationSetting.build_from_defaults(
        additional_wes_params: {
          reserved_key => { "type" => "string" }
        }
      )

      assert_not settings.valid?, "expected #{reserved_key} to be rejected"
      assert_includes settings.errors[:additional_wes_params].join(" "), reserved_key
    end
  end

  test "additional_wes_params reserved key check is skipped for non-hash values" do
    settings = ApplicationSetting.build_from_defaults(additional_wes_params: [ "createdBy" ])

    assert_not settings.valid?
    assert_not settings.errors[:additional_wes_params].any? { |error| error.include?("reserved") }
  end

  test "#max_personal_access_token_lifetime_in_days returns the value of max_personal_access_token_lifetime_in_days" do
    settings = ApplicationSetting.create_from_defaults
    assert_equal 365, settings.max_personal_access_token_lifetime_in_days
    settings.update(max_personal_access_token_lifetime_in_days: 20)
    assert_equal 20, settings.max_personal_access_token_lifetime_in_days
  end

  test "eligible_user_opt_in_features returns features with all-user allowlist" do
    user = users(:john_doe)
    settings = ApplicationSetting.build_from_defaults(user_opt_in_features: user_opt_in_feature_config)

    features = settings.eligible_user_opt_in_features(user)

    assert_equal [ :data_grid_samples_table ], features.pluck(:key)
    assert_equal "Data Grid Samples Table", features.first[:name]
    assert_equal "Enable the new data grid for the samples table.", features.first[:description]
    assert_not features.first[:enabled]
  end

  test "eligible_user_opt_in_features uses case-insensitive email allowlist matching" do
    user = users(:john_doe)
    config = user_opt_in_feature_config(allowlist: [ user.email.upcase ])
    settings = ApplicationSetting.build_from_defaults(user_opt_in_features: config)

    features = settings.eligible_user_opt_in_features(user)

    assert_equal [ :data_grid_samples_table ], features.pluck(:key)
  end

  test "eligible_user_opt_in_features excludes users missing from email allowlist" do
    user = users(:john_doe)
    config = user_opt_in_feature_config(allowlist: [ users(:jane_doe).email ])
    settings = ApplicationSetting.build_from_defaults(user_opt_in_features: config)

    assert_empty settings.eligible_user_opt_in_features(user)
  end

  test "eligible_user_opt_in_features excludes feature keys missing from flipper feature config" do
    user = users(:john_doe)
    config = user_opt_in_feature_config(feature_key: :unknown_experiment, allowlist: "all")
    settings = ApplicationSetting.build_from_defaults(user_opt_in_features: config)

    assert_empty settings.eligible_user_opt_in_features(user)
  end

  test "eligible_user_opt_in_features reports actor-specific enabled state" do
    user = users(:john_doe)
    settings = ApplicationSetting.build_from_defaults(user_opt_in_features: user_opt_in_feature_config)

    Flipper.enable_actor(:data_grid_samples_table, user)

    feature = settings.eligible_user_opt_in_features(user).first

    assert feature[:enabled]
  ensure
    Flipper.disable_actor(:data_grid_samples_table, user)
  end

  test "eligible_user_opt_in_features localizes feature metadata with english fallback" do
    user = users(:john_doe)
    settings = ApplicationSetting.build_from_defaults(user_opt_in_features: user_opt_in_feature_config)

    I18n.with_locale(:fr) do
      feature = settings.eligible_user_opt_in_features(user).first

      assert_equal "Tableau de données des échantillons", feature[:name]
      assert_equal "Activer la nouvelle grille de données pour le tableau des échantillons.",
                   feature[:description]
    end
  end

  test "opt_in_feature_payload returns configured feature metadata regardless of allowlist" do
    user = users(:john_doe)
    config = user_opt_in_feature_config(allowlist: [ users(:jane_doe).email ])
    settings = ApplicationSetting.build_from_defaults(user_opt_in_features: config)

    feature = settings.opt_in_feature_payload(:data_grid_samples_table, user)

    assert_equal :data_grid_samples_table, feature[:key]
    assert_equal "Data Grid Samples Table", feature[:name]
    assert_equal false, feature[:enabled]
  end

  test "opt_in_feature_payload returns nil for unknown feature key" do
    user = users(:john_doe)
    settings = ApplicationSetting.build_from_defaults(user_opt_in_features: user_opt_in_feature_config)

    assert_nil settings.opt_in_feature_payload(:unknown_feature, user)
  end

  test "opt_in_feature_payload returns nil for an available feature without configuration" do
    settings = ApplicationSetting.build_from_defaults(user_opt_in_features: {})

    assert_nil settings.opt_in_feature_payload(:data_grid_samples_table, users(:john_doe))
  end

  test "opt_in_state reports all_users when allowlist is all" do
    settings = ApplicationSetting.build_from_defaults(user_opt_in_features: user_opt_in_feature_config)

    assert_equal "all_users", settings.opt_in_state(:data_grid_samples_table)
  end

  test "opt_in_state reports allowlist when allowlist is a populated array" do
    config = user_opt_in_feature_config(allowlist: [ users(:john_doe).email ])
    settings = ApplicationSetting.build_from_defaults(user_opt_in_features: config)

    assert_equal "allowlist", settings.opt_in_state(:data_grid_samples_table)
  end

  test "opt_in_state reports off when the feature has no configuration" do
    settings = ApplicationSetting.build_from_defaults(user_opt_in_features: {})

    assert_equal "off", settings.opt_in_state(:data_grid_samples_table)
  end

  test "opt_in_feature_eligible_for_user? is true when allowlist is all" do
    user = users(:john_doe)
    settings = ApplicationSetting.build_from_defaults(user_opt_in_features: user_opt_in_feature_config)

    assert settings.opt_in_feature_eligible_for_user?(:data_grid_samples_table, user)
  end

  test "opt_in_feature_eligible_for_user? matches allowlist emails case-insensitively" do
    user = users(:john_doe)
    config = user_opt_in_feature_config(allowlist: [ user.email.upcase ])
    settings = ApplicationSetting.build_from_defaults(user_opt_in_features: config)

    assert settings.opt_in_feature_eligible_for_user?(:data_grid_samples_table, user)
  end

  test "opt_in_feature_eligible_for_user? is false when the user is not in the allowlist" do
    user = users(:john_doe)
    config = user_opt_in_feature_config(allowlist: [ users(:jane_doe).email ])
    settings = ApplicationSetting.build_from_defaults(user_opt_in_features: config)

    assert_not settings.opt_in_feature_eligible_for_user?(:data_grid_samples_table, user)
  end

  test "opt_in_feature_eligible_for_user? is false when the feature has no configuration" do
    user = users(:john_doe)
    settings = ApplicationSetting.build_from_defaults(user_opt_in_features: {})

    assert_not settings.opt_in_feature_eligible_for_user?(:data_grid_samples_table, user)
  end

  test "opt_in_feature_eligible_for_user? is false for features missing from the flipper config" do
    user = users(:john_doe)
    config = user_opt_in_feature_config(feature_key: :unknown_experiment, allowlist: "all")
    settings = ApplicationSetting.build_from_defaults(user_opt_in_features: config)

    assert_not settings.opt_in_feature_eligible_for_user?(:unknown_experiment, user)
  end

  test "opt_in_feature_eligible_for_user? is false for a blank feature key" do
    settings = ApplicationSetting.build_from_defaults(user_opt_in_features: user_opt_in_feature_config)

    assert_not settings.opt_in_feature_eligible_for_user?(nil, users(:john_doe))
  end
end

# frozen_string_literal: true

require "simplecov"

SimpleCov.command_name ENV.fetch("SIMPLECOV_COMMAND_NAME", "minitest")
# In CI each job only stores .resultset.json; the coverage job builds the reports
SimpleCov.formatter false if ENV["CI"] == "true"
SimpleCov.start

require "public_activity/testing"

ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require "action_policy/test_helper"
require "mocha/minitest"
require "minitest/mock"
require "test_helpers/analyze_after_fixture_load"
require "test_helpers/array_helpers"
require "test_helpers/workflow_execution_advanced_search_helper"
require "test_helpers/samples_table_helper"
require "test_helpers/advanced_search_helper"
require "test_helpers/dashboard_sorting_helper"
require "test_helpers/sorting_test_helper"
require "test_helpers/w3c_validation_helpers"
require "test_helpers/user_opt_in_features_test_helper"
require "test_helpers/ip_test_helpers"
require "test_helpers/system_accounts_helper"
require "test_helpers/pagy_rescue_test_helper"
require "turbo/broadcastable/test_helper"
require "minitest/retry"

Minitest::Retry.use! if ENV["CI"] == "true"

# Runs once every test file is loaded and before parallel workers fork, so a local
# `bin/rails test:system` merges with `bin/rails test` coverage instead of replacing it
module SystemTestCoverageName
  def self.minitest_plugin_init(_options)
    return if ENV.key?("SIMPLECOV_COMMAND_NAME") || !defined?(ActionDispatch::SystemTestCase)

    runnables = Minitest::Runnable.runnables.select { |runnable| runnable.runnable_methods.any? }
    SimpleCov.command_name "system" if runnables.any? && runnables.all? { |runnable| runnable < ActionDispatch::SystemTestCase }
  end
end
Minitest.extensions << SystemTestCoverageName

module ActiveSupport
  class TestCase
    parallelize_setup do |worker|
      Capybara.server_port = 43_567 + worker if ENV.key?("BROWSERLESS_HOST")
      ActiveStorage::Blob.service.root = "#{ActiveStorage::Blob.service.root}-#{worker}"
    end

    parallelize_teardown do |worker|
      FileUtils.rm_rf(Rails.root.join("tmp/storage-#{worker}"))
    end

    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors) unless ENV["RUBY_LSP_TEST_RUNNER"]

    Minitest.after_run do
      FileUtils.rm_rf(Rails.root.join("tmp/storage"))
    end

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # Add more helper methods to be used by all tests here...
    include Devise::Test::IntegrationHelpers
    include ActionPolicy::TestHelper
    include ArrayHelpers
    include WorkflowExecutionAdvancedSearchHelper
    include IPTestHelpers
    include ActiveJob::TestHelper
    include ActionMailer::TestHelper
    include Turbo::Broadcastable::TestHelper
    include W3cValidationHelpers
    include SortingTestHelper
    include UserOptInFeaturesTestHelper
    include PagyRescueTestHelper

    PublicActivity.enabled = true
  end
end

class ActionDispatch::IntegrationTest # rubocop:disable Style/ClassAndModuleChildren
  # Shared samples-table assertions rely on assert_select, so scope them to
  # request-level tests rather than the whole ActiveSupport::TestCase base.
  include SamplesTableHelper
  include AdvancedSearchHelper
end

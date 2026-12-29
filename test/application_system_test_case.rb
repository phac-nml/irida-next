# frozen_string_literal: true

require "test_helper"
require "cgi"
require "test_helpers/axe_helpers"
require "test_helpers/better_rails_system_tests"
require "test_helpers/capybara_setup"
require "test_helpers/playwright_setup"
require "test_helpers/html5_helpers"
require "test_helpers/system_test_ui_helper"
require "action_dispatch/system_test_case"

# Keep local `bin/rails test:system` coverage from replacing `bin/rails test` results (set before workers fork)
SimpleCov.command_name "system" unless ENV.key?("SIMPLECOV_COMMAND_NAME")

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :irida_next_playwright

  include AxeHelpers
  include BetterRailsSystemTests
  include HTML5Helpers
  include SystemTestUiHelper
  include Warden::Test::Helpers

  Warden.test_mode!
end

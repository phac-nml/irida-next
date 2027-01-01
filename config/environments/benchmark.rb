# frozen_string_literal: true

# Used only by the release benchmark harness (bin/benchmark): production settings, minus SSL
# enforcement and stdout logging, so it can be driven locally over plain HTTP. Jobs are still enqueued
# into GoodJob (as in production) but never executed, so background work can't skew measurements.
require_relative "production"

Rails.application.configure do
  config.assume_ssl = false
  config.force_ssl = false
  config.public_file_server.enabled = true
  config.server_timing = true
  config.log_level = ENV.fetch("RAILS_LOG_LEVEL", "warn")
  config.logger = ActiveSupport::TaggedLogging.logger(Rails.root.join("log/benchmark.log").to_s)
  config.good_job.execution_mode = :external
  config.good_job.enable_cron = false
  config.action_mailer.perform_deliveries = false
  config.hosts.clear
end

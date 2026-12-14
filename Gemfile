# frozen_string_literal: true

source "https://rubygems.org"
git_source(:github) { |repo| "https://github.com/#{repo}.git" }

ruby "3.4.13"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.4"

# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem "propshaft"

# Use the Puma web server [https://github.com/puma/puma]
gem "puma", "~> 8.1"

# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"

# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"

# Rails Request.JS adds headers that are required by Rails applications
gem "requestjs-rails"

# Bundle and process CSS [https://github.com/rails/cssbundling-rails]
gem "cssbundling-rails"

# Build JSON APIs with ease [https://github.com/rails/jbuilder]
gem "jbuilder"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
# gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[windows jruby]

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem "thruster", require: false

# User ActiveAdmin for admin interface
gem "activeadmin", "~> 4.0.0.beta23"

# Use devise for auth
gem "devise", "~> 5.0.4"

# Use CORS for specifying safe urls for integrations that request access tokens
gem "rack-cors"

# Use OmniAuth auth
gem "oauth2", ">= 2.0.22"
gem "omniauth"
gem "omniauth-entra-id"
gem "omniauth-rails_csrf_protection"
gem "omniauth-saml"

# API Integrations
gem "faraday", "~> 2.16"
gem "faraday-follow_redirects"
gem "faraday-multipart"
gem "faraday-net_http_persistent", "~> 2.1"
gem "openssl", "~> 4.0"

gem "heroicon-rails", ">= 0.2.9"

# Pathogen View Components: default to the published tag. For local design sync with a
# sibling checkout at ../pathogen-view-components, set USE_LOCAL_PATHOGEN=1 (or
# PATHOGEN_VIEW_COMPONENTS_PATH to an absolute/relative path) before bundle install.
# Do not commit Gemfile.lock changes produced by local-path mode.
pathogen_view_components_opts =
  if (local_pathogen = ENV.fetch("PATHOGEN_VIEW_COMPONENTS_PATH", "")).strip != ""
    { path: local_pathogen }
  elsif ENV["USE_LOCAL_PATHOGEN"] == "1"
    { path: File.expand_path("../pathogen-view-components", __dir__) }
  else
    { github: "phac-nml/pathogen-view-components", tag: "v1.1.19" }
  end
gem "pathogen_view_components", **pathogen_view_components_opts

gem "reactionview", "~> 0.6.2"
gem "view_component", [ ">= 4.0", "< 5.0" ]

# ActiveRecord Cursor Paginate
gem "activerecord_cursor_paginate", "~> 0.4.1"

# Pagy
gem "pagy", "~> 43.6.1"

# Ransack
gem "ransack", "~> 6.1.3"

# Search Syntax
gem "search_syntax"

# Use Active Storage variants [https://guides.rubyonrails.org/active_storage_overview.html#transforming-images]
# gem "image_processing", "~> 1.2"

gem "graphiql-rails"
gem "graphql"

# postgresql
gem "pg"
gem "solid_cable"

# Authorization
gem "action_policy"
gem "action_policy-graphql"

# Auditing
gem "logidze"

# Database functions
gem "fx"
# Soft delete records
gem "paranoia"

# Pin json gem to avoid breaking changes in version 3.x
gem "json", "< 3.0"

# Validate json schema's
gem "activerecord_json_validator", "~> 3.1.0"

# ActiveStorage
gem "active_storage_validations"
gem "aws-sdk-s3", require: false
gem "azure-blob", github: "phac-nml/azure-blob", branch: "put-blob-from-url_single_and_multiple", require: false
gem "google-cloud-storage", "~> 1.63", require: false

# job queueing
gem "good_job", "~> 4.18.2"

# spreadsheet parser [https://github.com/roo-rb/roo]
gem "roo", "~> 3.0.0"
gem "roo-xls"
gem "spreadsheet", "1.3.6"

# activity tracking
gem "public_activity"

# create zip file for data exports
gem "zip_kit"

# set expiry date for data exports
gem "business_time"
gem "holidays"

# csv
gem "csv"

# write xlsx
gem "caxlsx"

# renders client's local time zone
gem "local_time", "~> 3.0", ">= 3.0.2"

# OpenTelemetry
gem "opentelemetry-api"
gem "opentelemetry-common"
gem "opentelemetry-exporter-otlp"
gem "opentelemetry-exporter-otlp-metrics"
gem "opentelemetry-instrumentation-active_job"
gem "opentelemetry-metrics-api"
gem "opentelemetry-metrics-sdk"
gem "opentelemetry-sdk"

# progress bar for rake tasks
gem "ruby-progressbar"

# feature flags
flipper_version = "~> 1.4.0"
gem "flipper-active_record", flipper_version
gem "flipper-ui", flipper_version

# Expression calculator
gem "dentaku"

# Git interaction
gem "git"

group :development, :rubocop do
  # rubocop
  gem "rubocop", require: false
  gem "rubocop-graphql", require: false
  gem "rubocop-rails-omakase", require: false
end

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[mri windows], require: "debug/prelude"

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem "bundler-audit", require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Benchmarking tool used to compare performance of service implementations
  gem "benchmark-ips", require: false
end

group :development do
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"

  gem "faker"

  # LookBook
  gem "actioncable"
  gem "listen"
  gem "lookbook", "~> 2.3"

  # i18n-tasks
  gem "i18n-tasks", "~> 1.2.1", require: false

  # git hooks
  gem "lefthook", "~> 2.3", require: false
end

group :test do
  # Use system testing [https://guides.rubyonrails.org/testing.html#system-testing]
  gem "capybara"
  gem "capybara-playwright-driver"
  gem "playwright-ruby-client", "1.64.1"

  # Compiles Ruby DSL fixture definitions into Rails fixture YAML files [https://github.com/rubymonolith/fixturebot]
  gem "fixturebot-rails"

  gem "minitest-retry", require: false
  gem "mocha", require: false

  gem "simplecov", require: false
  gem "timecop"

  gem "w3c_validators"
  gem "webmock"
end

gem "activerecord-session_store", "~> 2.3"

gem "minitest", "~> 5.27"

gem "rails_icons", "~> 1.10"

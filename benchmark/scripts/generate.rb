# frozen_string_literal: true

# Loads the benchmark data set into the (empty) database. Run by bin/benchmark through
# `bin/rails runner` in RAILS_ENV=benchmark with BENCHMARK_DATABASE and BENCHMARK_PROFILE set.
require "yaml"
require_relative "../app/release_benchmark/data_generator"

profile_name = ENV.fetch("BENCHMARK_PROFILE", "tiny")
profiles = YAML.safe_load_file(File.expand_path("../config/profiles.yml", __dir__))
profile = profiles.fetch(profile_name) { abort("Unknown benchmark profile #{profile_name}") }

abort("Refusing to generate data into a non-empty database") if User.unscoped.exists?

$stdout.sync = true
puts "Generating #{profile_name} benchmark data into #{ActiveRecord::Base.connection_db_config.database}"
plan = ReleaseBenchmark::DataPlan.new(profile)
ReleaseBenchmark::DataGenerator.new(plan).call
puts "Done: #{plan.users.size} users, #{plan.groups.size} groups, #{plan.projects.size} projects, " \
     "#{plan.total_samples} samples"

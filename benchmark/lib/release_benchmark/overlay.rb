# frozen_string_literal: true

require "fileutils"
require_relative "shell"

module ReleaseBenchmark
  # Copies the harness and the benchmark Rails environment into a checkout of any release, so old
  # releases (which predate the harness) can be benchmarked with exactly the same cases.
  module Overlay
    YAML_FILES = {
      "database.yml.fragment" => "config/database.yml",
      "cable.yml" => "config/cable.yml",
      "auth_config.yml" => "config/authentication/auth_config.yml",
      "cors_config.yml" => "config/integrations/cors_config.yml"
    }.freeze

    module_function

    def apply!(source_root, target_root)
      return if File.expand_path(source_root) == File.expand_path(target_root)

      harness = File.join(target_root, "benchmark")
      FileUtils.rm_rf(harness)
      FileUtils.cp_r(File.join(source_root, "benchmark"), harness)
      FileUtils.cp(File.join(source_root, "config/environments/benchmark.rb"),
                   File.join(target_root, "config/environments/benchmark.rb"))

      YAML_FILES.each do |fragment, relative|
        target = File.join(target_root, relative)
        next unless File.exist?(target)
        next if File.read(target).match?(/^benchmark:/)

        File.open(target, "a") do |file|
          file.write("\n", File.read(File.join(source_root, "benchmark/config/overlay", fragment)))
        end
      end

      link_pipeline_cache!(source_root, target_root)
    end

    # Reuse the already-mirrored pipeline repositories so booting a release doesn't hit the network.
    def link_pipeline_cache!(source_root, target_root)
      %w[pipelines pipeline_repos].each do |dir|
        source = File.join(source_root, "private", dir)
        target = File.join(target_root, "private", dir)
        next unless File.directory?(source)
        next if File.exist?(target)

        FileUtils.mkdir_p(File.dirname(target))
        FileUtils.cp_r(source, target)
      end
    end
  end
end

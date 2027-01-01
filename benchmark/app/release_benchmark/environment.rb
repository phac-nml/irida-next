# frozen_string_literal: true

require "etc"

module ReleaseBenchmark
  # Records what the numbers were measured on, so reports can flag unequal comparisons.
  module Environment
    PG_SETTINGS = %w[
      server_version shared_buffers work_mem effective_cache_size random_page_cost max_parallel_workers_per_gather jit
    ].freeze
    ROW_COUNT_TABLES = %w[
      users namespaces projects samples members namespace_group_links attachments workflow_executions
      samples_workflow_executions activities metadata_templates data_exports
    ].freeze

    module_function

    def capture(features: [])
      connection = ActiveRecord::Base.connection
      {
        "ruby" => RUBY_DESCRIPTION,
        "rails" => Rails.version,
        "postgres" => connection.select_value("SELECT version()"),
        "postgres_settings" => PG_SETTINGS.index_with do |name|
          connection.select_value("SELECT current_setting(#{connection.quote(name)})")
        end,
        "host" => host,
        "features" => features,
        "captured_at" => Time.now.utc.iso8601
      }
    end

    def row_counts
      connection = ActiveRecord::Base.connection
      ROW_COUNT_TABLES.select { |table| connection.table_exists?(table) }.index_with do |table|
        connection.select_value("SELECT COUNT(*) FROM #{connection.quote_table_name(table)}").to_i
      end
    end

    def host
      memory = if File.exist?("/proc/meminfo")
        File.read("/proc/meminfo")[/MemTotal:\s+(\d+)/, 1].to_i * 1024
      else
        `sysctl -n hw.memsize 2>/dev/null`.to_i
      end
      {
        "platform" => RUBY_PLATFORM,
        "cpus" => Etc.nprocessors,
        "memory_gb" => (memory / 1024.0**3).round(1),
        "hostname" => Socket.gethostname
      }
    end
  end
end

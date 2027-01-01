# frozen_string_literal: true

require "timeout"
require_relative "../../lib/release_benchmark/stats"
require_relative "../../lib/release_benchmark/plan_fingerprint"

module ReleaseBenchmark
  class CaseTimeout < StandardError
  end

  # Timing helpers shared by all suites.
  module Measure
    MIN_ITERATIONS = 3
    IGNORED_SQL = %w[SCHEMA TRANSACTION].freeze

    module_function

    def now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def elapsed_ms(started)
      ((now - started) * 1000).round(3)
    end

    # Runs the block `warmup` times untimed, then up to `iterations` times (at least MIN_ITERATIONS,
    # stopping early once `max_seconds` has passed). Returns the samples in ms. With `self_timed`, the
    # block returns its own duration in ms (to exclude setup work from the sample).
    def repeat(settings, self_timed: false)
      warmup = settings.fetch("warmup", 2)
      iterations = settings.fetch("iterations", 20)
      deadline = now + settings.fetch("max_seconds", 60)
      warmup.times { yield }
      samples = []
      while samples.size < iterations && (samples.size < MIN_ITERATIONS || now < deadline)
        started = now
        result = yield
        samples << (self_timed ? result : elapsed_ms(started))
      end
      samples
    end

    # Counts queries and database time (ms) issued inside the block.
    def track_sql
      stats = { "sql_queries" => 0, "sql_ms" => 0.0 }
      callback = lambda do |event|
        next if IGNORED_SQL.include?(event.payload[:name]) || event.payload[:cached]

        stats["sql_queries"] += 1
        stats["sql_ms"] += event.duration
      end
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { yield }
      stats["sql_ms"] = stats["sql_ms"].round(3)
      stats
    end

    def explain(relation)
      sql = relation.to_sql
      json = ActiveRecord::Base.connection.select_value("EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) #{sql}")
      parsed = JSON.parse(json)
      top = parsed.first
      plan = top["Plan"]
      {
        "fingerprint" => PlanFingerprint.call(parsed),
        "planning_ms" => top["Planning Time"],
        "execution_ms" => top["Execution Time"],
        "shared_hit_blocks" => plan["Shared Hit Blocks"],
        "shared_read_blocks" => plan["Shared Read Blocks"],
        "temp_written_blocks" => plan["Temp Written Blocks"],
        "rows" => plan["Actual Rows"],
        "outline" => PlanFingerprint.outline(parsed),
        "sql" => sql
      }
    end

    def rss_mb
      if File.exist?("/proc/self/status")
        kb = File.read("/proc/self/status")[/VmRSS:\s+(\d+)/, 1]
        return (kb.to_i / 1024.0).round(1) if kb
      end
      (`ps -o rss= -p #{Process.pid}`.to_i / 1024.0).round(1)
    end

    # Samples RSS in a background thread while the block runs; returns [block result, peak MB].
    def with_peak_rss(interval: 0.25)
      peak = rss_mb
      sampler = Thread.new do
        loop do
          sleep interval
          current = rss_mb
          peak = current if current > peak
        end
      end
      result = yield
      [ result, [ peak, rss_mb ].max ]
    ensure
      sampler&.kill
    end

    def with_timeout(seconds, &)
      Timeout.timeout(seconds, CaseTimeout, &)
    end
  end
end

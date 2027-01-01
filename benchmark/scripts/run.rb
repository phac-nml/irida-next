# frozen_string_literal: true

# Runs benchmark suites inside a release checkout (`bin/rails runner benchmark/scripts/run.rb`) against
# an already loaded and migrated database, writing a result document to BENCHMARK_OUTPUT.
#
# Environment:
#   BENCHMARK_PROFILE      profile name from benchmark/config/profiles.yml (default "large")
#   BENCHMARK_SUITES       comma separated: queries,http,browser,imports (default: all but imports)
#   BENCHMARK_FILTER       only run cases whose key matches this regular expression
#   BENCHMARK_FEATURES     comma separated Flipper features to enable before running
#   BENCHMARK_OUTPUT       result path (default tmp/benchmarks/run.json)
#   BENCHMARK_PORT         port for the Puma server used by the http and browser suites
#   BENCHMARK_LIST=1       write the matching import case keys as a JSON array instead of running
#   BENCHMARK_IMPORT_CASE  run only this import case (the orchestrator runs each on a database clone)

root = Rails.root.join("benchmark")
Dir[root.join("app/release_benchmark/*.rb")].sort.each { |file| require file }
require root.join("lib/release_benchmark/results").to_s

module ReleaseBenchmark
  class Run
    def initialize(root)
      @root = root
      @profile_name = ENV.fetch("BENCHMARK_PROFILE", "large")
      profiles = YAML.load_file(root.join("config/profiles.yml"))
      @profile = profiles.fetch(@profile_name) { abort "Unknown benchmark profile #{@profile_name}" }
      ReleaseBenchmark.profile = @profile
      ReleaseBenchmark.profile_name = @profile_name
      @suites = ENV.fetch("BENCHMARK_SUITES", "queries,http,browser").split(",").map(&:strip)
      @filter = ENV["BENCHMARK_FILTER"].presence&.then { |pattern| Regexp.new(pattern) }
      @output = ENV.fetch("BENCHMARK_OUTPUT", Rails.root.join("tmp/benchmarks/run.json").to_s)
      @port = Integer(ENV.fetch("BENCHMARK_PORT", "4999"))
    end

    def call
      ReleaseBenchmark.load_suites(@root.to_s, @suites)
      if ENV["BENCHMARK_LIST"].present?
        return Results.write(@output, selected("imports").map(&:key))
      end

      @features = enable_features
      @context = Context.new(@profile)
      @document = {
        "schema_version" => Results::SCHEMA_VERSION,
        "label" => ENV.fetch("BENCHMARK_LABEL", "run"),
        "ref" => ENV["BENCHMARK_REF"],
        "sha" => ENV["BENCHMARK_SHA"],
        "profile" => @profile_name,
        "environment" => Environment.capture(features: @features),
        "data" => { "row_counts" => Environment.row_counts },
        "cases" => {}
      }
      run_queries
      run_server_suites
      run_imports
      Results.write(@output, @document)
      log "Wrote #{@document['cases'].size} case results to #{@output}"
    end

    private

    def selected(suite)
      return [] unless @suites.include?(suite)

      ReleaseBenchmark.cases.select { |kase| kase.suite == suite && (@filter.nil? || @filter.match?(kase.key)) }
    end

    def run_queries
      runner = QueryRunner.new(@context)
      selected("queries").each { |kase| record(kase) { runner.run(kase) } }
    end

    def run_server_suites
      http = selected("http")
      browser = selected("browser")
      return if http.empty? && browser.empty?

      Server.run(port: @port) do |server|
        runner = HttpRunner.new(@context, server.url)
        http.each { |kase| record(kase) { runner.run(kase) } }
        run_browser(browser, server.url)
      end
    end

    def run_browser(cases, url)
      return if cases.empty?

      unless BrowserRunner.available?
        cases.each { |kase| skip(kase, "playwright-ruby-client is not available in this release") }
        return
      end
      BrowserRunner.new(@context, url).open do |runner|
        cases.each { |kase| record(kase) { runner.run(kase) } }
      end
    end

    def run_imports
      cases = selected("imports")
      only = ENV["BENCHMARK_IMPORT_CASE"].presence
      cases = cases.select { |kase| kase.key == only } if only
      runner = ImportRunner.new(@context)
      cases.each { |kase| record(kase) { runner.run(kase) } }
    end

    def record(kase)
      available, reason = kase.available?(@context)
      return skip(kase, reason) unless available

      log "#{kase.key} ..."
      result = yield
      entry = { "suite" => kase.suite, "status" => "ok" }.merge(result)
      entry["stats"] = Stats.summarize(entry["samples"])
      entry.fetch("secondary", {}).each_value { |metric| metric["stats"] = Stats.summarize(metric["samples"]) }
      @document["cases"][kase.key] = entry
      log format("%<key>s p50 %<p50>.1f ms (n=%<n>d)", key: kase.key, p50: entry["stats"]["p50"], n: entry["stats"]["n"])
    rescue CaseTimeout => e
      failure(kase, "timeout", e)
    rescue StandardError => e
      failure(kase, "error", e)
    end

    def skip(kase, reason)
      log "#{kase.key} skipped: #{reason}"
      @document["cases"][kase.key] = { "suite" => kase.suite, "status" => "skipped", "message" => reason, "samples" => [] }
    end

    def failure(kase, status, error)
      log "#{kase.key} #{status}: #{error.class}: #{error.message}"
      Rails.logger.error([ error.message, *error.backtrace&.first(15) ].join("\n"))
      ActiveRecord::Base.connection.rollback_transaction if ActiveRecord::Base.connection.transaction_open?
      @document["cases"][kase.key] = {
        "suite" => kase.suite, "status" => status, "message" => "#{error.class}: #{error.message}".truncate(500),
        "samples" => []
      }
    end

    def enable_features
      ENV["BENCHMARK_FEATURES"].to_s.split(",").map(&:strip).reject(&:empty?).each { |name| Flipper.enable(name) }
      Flipper.features.select(&:enabled?).map { |feature| feature.name.to_s }.sort
    rescue StandardError => e
      log "Could not read Flipper features: #{e.message}"
      []
    end

    def log(message)
      $stdout.puts("[#{ENV.fetch('BENCHMARK_LABEL', 'run')}] #{message}")
      $stdout.flush
    end
  end
end

ReleaseBenchmark::Run.new(root).call

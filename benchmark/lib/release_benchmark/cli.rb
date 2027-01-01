# frozen_string_literal: true

require "optparse"
require_relative "orchestrator"
require_relative "report"
require_relative "results"

module ReleaseBenchmark
  # Command line interface for bin/benchmark.
  class CLI
    USAGE = <<~TEXT
      Usage:
        bin/benchmark compare BASELINE_REF CANDIDATE_REF [options]   Benchmark two releases side by side
        bin/benchmark run REF [--db NAME] [--out FILE] [options]     Benchmark one release and write JSON
        bin/benchmark data REF [--profile NAME]                      Build (or reuse) the data dump for REF
        bin/benchmark report BASELINE.json CANDIDATE.json [--out F]  Compare two result files
        bin/benchmark clean                                          Drop benchmark databases and checkouts

      Options:
    TEXT

    def self.start(argv, root:)
      new(root:).call(argv)
    end

    def initialize(root:)
      @root = root
      @options = Orchestrator::Options.new(
        profile: "large", rounds: 2, import_rounds: 1, only: nil, filter: nil, keep: false, threshold: 10.0,
        noise_floor: 5.0, features: nil, out_dir: nil, port: default_port
      )
    end

    def call(argv)
      command = argv.shift
      parser.parse!(argv)
      case command
      when "compare"
        expect_args!(argv, 2)
        orchestrator.compare(*argv)
      when "run"
        expect_args!(argv, 1)
        orchestrator.run(argv.first, database: @database, out: @out)
      when "data"
        expect_args!(argv, 1)
        orchestrator.data(argv.first)
      when "report"
        expect_args!(argv, 2)
        report(*argv)
      when "clean"
        orchestrator.clean
      else
        abort(parser.to_s)
      end
    end

    private

    def orchestrator
      Orchestrator.new(root: @root, options: @options)
    end

    def report(baseline_path, candidate_path)
      report = Report.new(Results.load(baseline_path), Results.load(candidate_path),
                          threshold_pct: @options.threshold, noise_floor_ms: @options.noise_floor)
      File.write(@out, report.to_markdown) if @out
      puts report.to_markdown
    end

    def expect_args!(argv, count)
      abort(parser.to_s) unless argv.size == count
    end

    def default_port
      ENV["WEB_PORT"] ? ENV["WEB_PORT"].to_i + 1000 : 4999
    end

    def parser
      @parser ||= OptionParser.new do |opts|
        opts.banner = USAGE
        opts.on("--profile NAME", "Data profile from benchmark/config/profiles.yml (default: large)") do |value|
          @options.profile = value
        end
        opts.on("--rounds N", Integer, "Interleaved rounds per release (default: 2)") { |value| @options.rounds = value }
        opts.on("--import-rounds N", Integer, "Rounds of the import suite (default: 1)") do |value|
          @options.import_rounds = value
        end
        opts.on("--only SUITES", Array, "Comma-separated subset of: #{Orchestrator::SUITES.join(', ')}") do |value|
          unknown = value - Orchestrator::SUITES
          abort("Unknown suite(s): #{unknown.join(', ')}") unless unknown.empty?
          @options.only = value
        end
        opts.on("--filter PATTERN", "Only run cases whose key matches this regular expression") do |value|
          @options.filter = value
        end
        opts.on("--features LIST", "Comma-separated Flipper features to enable in both releases") do |value|
          @options.features = value
        end
        opts.on("--threshold PCT", Float, "Regression threshold in percent (default: 10)") do |value|
          @options.threshold = value
        end
        opts.on("--noise-floor MS", Float, "Ignore changes smaller than this many ms (default: 5)") do |value|
          @options.noise_floor = value
        end
        opts.on("--port PORT", Integer, "Port for the benchmark server (default: WEB_PORT + 1000)") do |value|
          @options.port = value
        end
        opts.on("--db NAME", "run: use this already-prepared database instead of restoring one") { |value| @database = value }
        opts.on("--out PATH", "run/report: output file") { |value| @out = value }
        opts.on("--out-dir DIR", "Directory for results (default: tmp/benchmarks/<timestamp>)") do |value|
          @options.out_dir = File.expand_path(value)
        end
        opts.on("--keep", "Keep the benchmark databases afterwards") { @options.keep = true }
      end
    end
  end
end

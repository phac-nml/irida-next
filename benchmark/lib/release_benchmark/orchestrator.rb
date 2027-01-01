# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "time"
require_relative "checkout"
require_relative "postgres"
require_relative "report"
require_relative "results"
require_relative "shell"

module ReleaseBenchmark
  # Drives a full benchmark: prepares checkouts, builds the shared data set, restores and migrates a
  # database per release, runs the suites interleaved, then writes the results and the report.
  class Orchestrator
    SUITES = %w[queries http browser imports].freeze
    DB_PREFIX = "irida_next_bench_"

    Options = Struct.new(:profile, :rounds, :import_rounds, :only, :filter, :keep, :threshold, :noise_floor,
                         :features, :out_dir, :port, keyword_init: true)

    attr_reader :root, :options

    def initialize(root:, options:)
      @root = root
      @options = options
      FileUtils.mkdir_p(out_dir)
    end

    def out_dir
      options.out_dir ||= File.join(root, "tmp/benchmarks", Time.now.strftime("%Y%m%d-%H%M%S"))
    end

    def log
      File.join(out_dir, "benchmark.log")
    end

    def compare(baseline_ref, candidate_ref)
      sides = { "baseline" => checkout(baseline_ref), "candidate" => checkout(candidate_ref) }
      sides.each_value { |side| side.prepare!(log:) }
      dump = ensure_dump(sides["baseline"])

      databases = sides.to_h { |label, side| [ label, database_name(label, side) ] }
      migration = sides.to_h { |label, side| [ label, restore!(side, databases[label], dump) ] }

      documents = Hash.new { |hash, key| hash[key] = [] }
      non_import = suites - [ "imports" ]
      unless non_import.empty?
        options.rounds.times do |round|
          order = round.even? ? sides.keys : sides.keys.reverse
          order.each do |label|
            documents[label] << run_suites(sides[label], databases[label], label, non_import, "round#{round + 1}")
          end
        end
      end
      if suites.include?("imports")
        options.import_rounds.times do |round|
          order = round.even? ? sides.keys : sides.keys.reverse
          order.each do |label|
            documents[label].concat(run_imports(sides[label], databases[label], label, "imports#{round + 1}"))
          end
        end
      end

      merged = sides.keys.to_h do |label|
        document = Results.merge(documents[label]) || empty_document(label, sides[label])
        document["label"] = label
        document["rounds"] = options.rounds
        document["migration_seconds"] = migration[label]
        [ label, Results.write(File.join(out_dir, "#{label}.json"), document) && document ]
      end
      write_report(merged["baseline"], merged["candidate"])
    ensure
      databases&.each_value { |db| Postgres.drop!(db) } unless options.keep
    end

    def run(ref, database: nil, out: nil)
      side = checkout(ref)
      side.prepare!(log:)
      label = "run"
      owned = database.nil?
      if owned
        database = database_name(label, side)
        migration = restore!(side, database, ensure_dump(side))
      end
      documents = []
      non_import = suites - [ "imports" ]
      documents << run_suites(side, database, label, non_import, "round1") unless non_import.empty?
      documents.concat(run_imports(side, database, label, "imports1")) if suites.include?("imports")
      document = Results.merge(documents) || empty_document(label, side)
      document["migration_seconds"] = migration
      path = Results.write(out || File.join(out_dir, "#{side.short_sha}.json"), document)
      puts "Results written to #{path}"
      path
    ensure
      Postgres.drop!(database) if owned && database && !options.keep
    end

    def data(ref)
      side = checkout(ref)
      side.prepare!(log:)
      path = ensure_dump(side)
      puts "Data dump: #{path}"
      path
    end

    def clean
      Postgres.psql!("SELECT datname FROM pg_database WHERE datname LIKE '#{DB_PREFIX}%'").split("\n").each do |name|
        Postgres.psql!(%(DROP DATABASE IF EXISTS "#{name}" WITH (FORCE)))
      end
      Dir.glob(File.join(root, "tmp/benchmarks/checkouts/*")).each do |path|
        Shell.run!("git", "worktree", "remove", "--force", path, chdir: root)
      end
    end

    def write_report(baseline, candidate)
      report = Report.new(baseline, candidate, threshold_pct: options.threshold, noise_floor_ms: options.noise_floor)
      File.write(File.join(out_dir, "report.md"), report.to_markdown)
      Results.write(File.join(out_dir, "report.json"), report.to_h)
      puts report.to_markdown
      puts "\nResults in #{out_dir}"
      report
    end

    private

    def checkout(ref)
      Checkout.new(root:, ref:)
    end

    def suites
      options.only.nil? || options.only.empty? ? SUITES : options.only
    end

    def database_name(label, side)
      "#{DB_PREFIX}#{label}_#{side.short_sha}"
    end

    # The dump is keyed by the commit it was generated on and by the generator's own sources, so
    # editing the generator or profiles invalidates it.
    def ensure_dump(side)
      sources = Dir.glob(File.join(root, "benchmark/{config/profiles.yml,app/release_benchmark/data_*.rb}")).sort
      digest = Digest::SHA256.hexdigest(sources.map { |file| File.read(file) }.join)[0, 10]
      path = File.join(root, "tmp/benchmarks/dumps", "#{side.sha[0, 12]}-#{options.profile}-#{digest}.dump")
      return path if File.exist?(path)

      FileUtils.mkdir_p(File.dirname(path))
      database = "#{DB_PREFIX}gen_#{side.short_sha}"
      puts "Generating the #{options.profile} data set on #{side.ref}; this can take a long time"
      Postgres.drop!(database)
      side.rails!("db:create", "db:schema:load", env: { "BENCHMARK_DATABASE" => database }, log:)
      side.runner!("benchmark/scripts/generate.rb",
                   env: { "BENCHMARK_DATABASE" => database, "BENCHMARK_PROFILE" => options.profile }, log:)
      Postgres.vacuum_analyze!(database)
      Postgres.dump!(database, "#{path}.partial")
      File.rename("#{path}.partial", path)
      path
    ensure
      Postgres.drop!(database) if database
    end

    # Restores the shared data set and migrates it to this release, like a real upgrade. Returns the
    # migration time in seconds.
    def restore!(side, database, dump)
      puts "Restoring data for #{side.ref} into #{database}"
      Postgres.drop!(database)
      env = { "BENCHMARK_DATABASE" => database }
      side.rails!("db:create", env:, log:)
      Postgres.restore!(database, dump)
      side.rails!("db:schema:load:jobs", "db:schema:load:cable", env:, log:)
      seconds = Shell.timed { side.rails!("db:migrate", env:, log:) }
      Postgres.vacuum_analyze!(database)
      seconds.round(2)
    end

    def run_suites(side, database, label, suites, tag)
      output = File.join(out_dir, "rounds", "#{label}-#{tag}.json")
      puts "Running #{suites.join(', ')} for #{label} #{side.ref} (#{tag})"
      side.runner!("benchmark/scripts/run.rb", env: runner_env(database, label, suites, output), log:)
      Results.load(output)
    end

    # Each import case gets its own throw-away copy of the database so imports never affect one
    # another (or the other suites) and commit exactly as they would in production.
    def run_imports(side, database, label, tag)
      list = File.join(out_dir, "rounds", "imports-list-#{side.short_sha}.json")
      side.runner!("benchmark/scripts/run.rb",
                   env: runner_env(database, label, [ "imports" ], list).merge("BENCHMARK_LIST" => "1"), log:)
      Results.load(list).map do |key|
        clone = "#{database}_imp"
        begin
          Postgres.clone!(database, clone)
          output = File.join(out_dir, "rounds", "#{label}-#{tag}-#{key.tr('/', '_')}.json")
          puts "Running #{key} for #{label} #{side.ref} (#{tag})"
          side.runner!("benchmark/scripts/run.rb",
                       env: runner_env(clone, label, [ "imports" ], output).merge("BENCHMARK_IMPORT_CASE" => key), log:)
          Results.load(output)
        ensure
          Postgres.drop!(clone)
        end
      end
    end

    def runner_env(database, label, suites, output)
      {
        "BENCHMARK_DATABASE" => database,
        "BENCHMARK_LABEL" => label,
        "BENCHMARK_PROFILE" => options.profile,
        "BENCHMARK_SUITES" => suites.join(","),
        "BENCHMARK_FILTER" => options.filter,
        "BENCHMARK_FEATURES" => options.features,
        "BENCHMARK_OUTPUT" => output,
        "BENCHMARK_PORT" => options.port.to_s,
        "SKIP_PIPELINE_INITIALIZATION" => nil
      }
    end

    def empty_document(label, side)
      { "schema_version" => Results::SCHEMA_VERSION, "label" => label, "ref" => side.ref, "sha" => side.sha,
        "profile" => options.profile, "cases" => {} }
    end
  end
end

# frozen_string_literal: true

require_relative "measure"
require_relative "import_files"

module ReleaseBenchmark
  class ImportFailed < StandardError
  end

  # Runs one import case once, against a throw-away clone of the benchmark database (the orchestrator
  # clones and drops it), reporting wall time, peak RSS and SQL volume.
  #
  # Cases declare `prepare:` (builds the spreadsheet and blob; not timed) and a block that performs the
  # import the same way the controller's job does and returns the number of rows imported.
  class ImportRunner
    DEFAULT_TIMEOUT = 1800

    def initialize(context)
      @context = context
      @files = ImportFiles.new(context)
    end

    def run(kase)
      state = kase.options.fetch(:prepare).call(@context, @files)
      timeout = kase.options.fetch(:timeout, DEFAULT_TIMEOUT)
      rows = nil
      sql = nil
      started = Measure.now
      _, peak = Measure.with_peak_rss do
        Measure.with_timeout(timeout) { sql = Measure.track_sql { rows = kase.block.call(@context, state) } }
      end
      elapsed = Measure.elapsed_ms(started)
      { "samples" => [ elapsed ], "extra" => sql.merge("peak_rss_mb" => peak, "rows" => rows,
                                                        "rows_per_second" => rows_per_second(rows, elapsed)) }
    end

    def self.check!(namespace)
      return if namespace.errors.empty?

      raise ImportFailed, namespace.errors.full_messages.first(3).join("; ")
    end

    # Batch sample imports only broadcast per-row failures, so check the rows actually landed.
    def self.imported_samples(project_ids)
      Sample.where(project_id: project_ids).where("name LIKE 'bench-import-%'").count
    end

    def self.check_created!(project_ids, expected, before:)
      created = imported_samples(project_ids) - before
      raise ImportFailed, "expected #{expected} imported samples, #{created} were created" unless created == expected
    end

    private

    def rows_per_second(rows, elapsed_ms)
      return nil unless rows.is_a?(Numeric) && elapsed_ms.positive?

      (rows / (elapsed_ms / 1000.0)).round(1)
    end
  end
end

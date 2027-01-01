# frozen_string_literal: true

require_relative "measure"

module ReleaseBenchmark
  # Times query cases with the query cache off, then captures one EXPLAIN (ANALYZE, BUFFERS) per
  # relation so plan changes between releases are visible in the report.
  class QueryRunner
    def initialize(context)
      @context = context
    end

    def run(kase)
      settings = @context.measure_settings.merge(kase.options.fetch(:measure, {}).transform_keys(&:to_s))
      ActiveRecord::Base.uncached do
        sql = nil
        rows = nil
        samples = Measure.repeat(settings) do
          sql = Measure.track_sql { rows = execute(build(kase)) }
        end
        relations = build(kase).select { |_, work| work.is_a?(ActiveRecord::Relation) }
        plans = relations.to_h { |label, relation| [ label, Measure.explain(relation) ] }
        {
          "samples" => samples,
          "explain" => explain_summary(plans),
          "extra" => sql.merge(rows)
        }
      end
    end

    private

    def build(kase)
      work = kase.block.call(@context)
      case work
      when Hash then work.transform_keys(&:to_s)
      else { "main" => work }
      end
    end

    def execute(works)
      works.each_with_object({ "rows" => 0 }) do |(_, work), totals|
        case work
        when ActiveRecord::Relation
          if work.respond_to?(:benchmark_count?)
            totals["count"] = work.connection.select_value(work.to_sql).to_i
          else
            totals["rows"] += work.to_a.size
          end
        when Proc then totals["rows"] += Array(work.call).size
        else raise ArgumentError, "query cases must return relations or procs, got #{work.class}"
        end
      end
    end

    def explain_summary(plans)
      return nil if plans.empty?

      fingerprint = plans.map { |label, plan| "#{label}:#{plan['fingerprint']}" }.join("|")
      {
        "fingerprint" => Digest::SHA256.hexdigest(fingerprint)[0, 16],
        "execution_ms" => plans.values.sum { |plan| plan["execution_ms"].to_f }.round(3),
        "planning_ms" => plans.values.sum { |plan| plan["planning_ms"].to_f }.round(3),
        "plans" => plans
      }
    end
  end
end

# frozen_string_literal: true

module ReleaseBenchmark
  # Summary statistics for a list of timing samples (milliseconds).
  module Stats
    module_function

    def summarize(samples)
      values = Array(samples).compact.map(&:to_f).sort
      return { "n" => 0 } if values.empty?

      mean = values.sum / values.size
      variance = values.sum { |v| (v - mean)**2 } / values.size
      {
        "n" => values.size,
        "min" => values.first.round(3),
        "p50" => percentile(values, 50).round(3),
        "p95" => percentile(values, 95).round(3),
        "max" => values.last.round(3),
        "mean" => mean.round(3),
        "stddev" => Math.sqrt(variance).round(3)
      }
    end

    # Linear interpolation between closest ranks; expects sorted input.
    def percentile(sorted, pct)
      return sorted.first if sorted.size == 1

      rank = (pct / 100.0) * (sorted.size - 1)
      lower = sorted[rank.floor]
      upper = sorted[rank.ceil]
      lower + ((upper - lower) * (rank - rank.floor))
    end
  end
end

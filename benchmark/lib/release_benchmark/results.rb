# frozen_string_literal: true

require "json"
require "fileutils"
require_relative "stats"

module ReleaseBenchmark
  # Reading, writing and merging benchmark result documents.
  #
  # A result document looks like:
  #   {
  #     "schema_version" => 1, "label" => "baseline", "ref" => "v1.2.0", "sha" => "...",
  #     "profile" => "large", "environment" => {...}, "data" => {...}, "migration_seconds" => 1.2,
  #     "cases" => {
  #       "queries/dashboard.projects.heavy" => {
  #         "suite" => "queries", "status" => "ok", "samples" => [...], "stats" => {...},
  #         "secondary" => { "ttfb_ms" => { "samples" => [...], "stats" => {...} } },
  #         "explain" => {...}, "extra" => {...}
  #       }
  #     }
  #   }
  module Results
    SCHEMA_VERSION = 1

    module_function

    def load(path)
      JSON.parse(File.read(path))
    end

    def write(path, document)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, JSON.pretty_generate(document))
      path
    end

    # Combines the documents produced by several interleaved rounds of the same ref into one.
    def merge(documents)
      documents = documents.compact
      return nil if documents.empty?

      merged = documents.first.merge("cases" => {}, "rounds" => documents.size)
      documents.each do |document|
        document.fetch("cases", {}).each do |key, entry|
          merged["cases"][key] = merge_case(merged["cases"][key], entry)
        end
        %w[migration_seconds data environment].each do |field|
          merged[field] ||= document[field]
        end
      end
      merged["cases"].each_value { |entry| restat(entry) }
      merged
    end

    def merge_case(existing, entry)
      return deep_dup(entry) if existing.nil?

      existing["samples"] = Array(existing["samples"]) + Array(entry["samples"])
      entry.fetch("secondary", {}).each do |metric, data|
        existing["secondary"] ||= {}
        existing["secondary"][metric] ||= { "samples" => [] }
        existing["secondary"][metric]["samples"] += Array(data["samples"])
      end
      existing["status"] = "ok" if entry["status"] == "ok"
      fingerprints = [ existing.dig("explain", "fingerprint"), entry.dig("explain", "fingerprint") ].compact.uniq
      existing["explain"]["unstable_plan"] = true if fingerprints.size > 1
      existing
    end

    def restat(entry)
      entry["stats"] = Stats.summarize(entry["samples"])
      entry.fetch("secondary", {}).each_value { |data| data["stats"] = Stats.summarize(data["samples"]) }
      entry
    end

    def deep_dup(value)
      JSON.parse(JSON.generate(value))
    end
  end
end

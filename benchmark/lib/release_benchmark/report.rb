# frozen_string_literal: true

require "json"

module ReleaseBenchmark
  # Compares two result documents and renders the differences as Markdown/JSON.
  class Report
    Row = Struct.new(:key, :suite, :verdict, :baseline, :candidate, :delta_ms, :delta_pct, :plan_changed, :note,
                     keyword_init: true) do
      def to_h
        super.transform_keys(&:to_s)
      end
    end

    VERDICT_ICONS = {
      regression: "🔴 slower",
      improvement: "🟢 faster",
      unchanged: "⚪ same",
      new: "🆕 new",
      removed: "➖ removed",
      error: "⚠️ error",
      skipped: "⏭️ skipped"
    }.freeze

    SUITE_ORDER = %w[queries http browser imports].freeze

    attr_reader :baseline, :candidate, :threshold_pct, :noise_floor_ms

    def initialize(baseline, candidate, threshold_pct: 10.0, noise_floor_ms: 5.0)
      @baseline = baseline
      @candidate = candidate
      @threshold_pct = threshold_pct.to_f
      @noise_floor_ms = noise_floor_ms.to_f
    end

    def rows
      @rows ||= begin
        keys = (baseline.fetch("cases", {}).keys | candidate.fetch("cases", {}).keys)
        keys.map { |key| build_row(key) }.sort_by { |row| [ SUITE_ORDER.index(row.suite) || 99, row.key ] }
      end
    end

    def counts
      rows.group_by(&:verdict).transform_values(&:size)
    end

    def to_h
      {
        "baseline" => header_for(baseline),
        "candidate" => header_for(candidate),
        "threshold_pct" => threshold_pct,
        "noise_floor_ms" => noise_floor_ms,
        "counts" => counts.transform_keys(&:to_s),
        "rows" => rows.map(&:to_h)
      }
    end

    def to_markdown
      lines = []
      lines << "# Release benchmark: #{label(baseline)} → #{label(candidate)}"
      lines << ""
      lines << "Regression/improvement: p50 changes by more than #{format_number(threshold_pct)}% " \
               "**and** by more than #{format_number(noise_floor_ms)} ms."
      lines << ""
      lines << summary_line
      lines << ""
      lines.concat(migration_lines)
      attention = rows.select { |row| %i[regression error].include?(row.verdict) || row.plan_changed }
      unless attention.empty?
        lines << "## Needs attention"
        lines << ""
        lines.concat(table(attention))
        lines << ""
      end
      rows.group_by(&:suite).sort_by { |suite, _| SUITE_ORDER.index(suite) || 99 }.each do |suite, suite_rows|
        lines << "## #{suite}"
        lines << ""
        lines.concat(table(suite_rows))
        lines.concat(import_resource_lines(suite_rows)) if suite == "imports"
        lines << ""
      end
      lines.concat(environment_lines)
      lines.join("\n")
    end

    private

    def build_row(key)
      base = baseline.dig("cases", key)
      cand = candidate.dig("cases", key)
      suite = (cand || base)["suite"] || key.split("/").first
      row = Row.new(key:, suite:, baseline: base&.dig("stats"), candidate: cand&.dig("stats"), plan_changed: false)

      row.verdict = status_verdict(base, cand)
      row.note = [ base&.dig("message"), cand&.dig("message") ].compact.uniq.join(" / ").then { |n| n.empty? ? nil : n }
      return row if row.verdict

      base_p50 = base.dig("stats", "p50").to_f
      cand_p50 = cand.dig("stats", "p50").to_f
      row.delta_ms = (cand_p50 - base_p50).round(3)
      row.delta_pct = base_p50.zero? ? nil : ((row.delta_ms / base_p50) * 100).round(1)
      row.verdict = timing_verdict(row.delta_ms, row.delta_pct)
      row.plan_changed = plan_changed?(base, cand)
      row
    end

    def status_verdict(base, cand)
      return :new if base.nil? || (base["status"] == "skipped" && cand&.dig("status") == "ok")
      return :removed if cand.nil?
      return :error if [ base["status"], cand["status"] ].intersect?(%w[error timeout])
      return :skipped if [ base["status"], cand["status"] ].include?("skipped")

      nil
    end

    def timing_verdict(delta_ms, delta_pct)
      return :unchanged if delta_pct.nil? || delta_ms.abs <= noise_floor_ms || delta_pct.abs <= threshold_pct

      delta_ms.positive? ? :regression : :improvement
    end

    def plan_changed?(base, cand)
      base_fp = base.dig("explain", "fingerprint")
      cand_fp = cand.dig("explain", "fingerprint")
      !base_fp.nil? && !cand_fp.nil? && base_fp != cand_fp
    end

    def table(rows)
      out = []
      out << "| Case | Result | Baseline p50 | Candidate p50 | Δ ms | Δ % | Baseline p95 | Candidate p95 | Plan |"
      out << "|---|---|---:|---:|---:|---:|---:|---:|---|"
      rows.each do |row|
        out << [
          "`#{row.key}`",
          VERDICT_ICONS.fetch(row.verdict, row.verdict.to_s) + (row.note ? " (#{row.note})" : ""),
          ms(row.baseline&.dig("p50")),
          ms(row.candidate&.dig("p50")),
          signed(row.delta_ms),
          row.delta_pct.nil? ? "" : "#{signed(row.delta_pct)}%",
          ms(row.baseline&.dig("p95")),
          ms(row.candidate&.dig("p95")),
          row.plan_changed ? "⚠️ changed" : ""
        ].join(" | ").then { |line| "| #{line} |" }
      end
      out
    end

    def import_resource_lines(rows)
      out = [ "", "| Import | Baseline peak RSS MB | Candidate peak RSS MB | Baseline SQL queries | Candidate SQL queries |",
              "|---|---:|---:|---:|---:|" ]
      rows.each do |row|
        base = baseline.dig("cases", row.key, "extra") || {}
        cand = candidate.dig("cases", row.key, "extra") || {}
        out << "| `#{row.key}` | #{base['peak_rss_mb']} | #{cand['peak_rss_mb']} | #{base['sql_queries']} | #{cand['sql_queries']} |"
      end
      out
    end

    def summary_line
      VERDICT_ICONS.filter_map { |verdict, icon| "#{icon}: #{counts[verdict]}" if counts[verdict] }.join(" · ")
    end

    def migration_lines
      seconds = candidate["migration_seconds"]
      return [] if seconds.nil?

      [ "Candidate migrations on the restored baseline data took **#{format_number(seconds)} s**.", "" ]
    end

    def environment_lines
      out = [ "## Environment", "" ]
      { "Baseline" => baseline, "Candidate" => candidate }.each do |name, doc|
        env = doc.fetch("environment", {})
        out << "- **#{name}**: #{label(doc)} (#{doc['sha']&.slice(0, 12)}), profile `#{doc['profile']}`, " \
               "rounds #{doc['rounds'] || 1}, Ruby #{env['ruby']}, Rails #{env['rails']}, #{env['postgres']}"
      end
      settings = candidate.dig("environment", "postgres_settings")
      out << "- **Postgres settings**: #{settings.map { |k, v| "#{k}=#{v}" }.join(', ')}" if settings
      counts = candidate.dig("data", "row_counts")
      out << "- **Rows**: #{counts.map { |k, v| "#{k}=#{v}" }.join(', ')}" if counts
      host = candidate.dig("environment", "host")
      out << "- **Host**: #{host.map { |k, v| "#{k}=#{v}" }.join(', ')}" if host
      out
    end

    def header_for(doc)
      doc.slice("label", "ref", "sha", "profile", "rounds", "migration_seconds")
    end

    def label(doc)
      doc["ref"] || doc["label"] || "?"
    end

    def ms(value)
      value.nil? ? "" : format_number(value)
    end

    def signed(value)
      return "" if value.nil?

      value.positive? ? "+#{format_number(value)}" : format_number(value)
    end

    def format_number(value)
      value = value.to_f
      value.abs >= 100 ? value.round.to_s : format("%.2f", value).sub(/\.?0+\z/, "")
    end
  end
end

# frozen_string_literal: true

require_relative '../config/environment'
require 'benchmark/ips'

# Compares the advanced-search group scope built before and after removing the
# unconditional `id IN (subquery)` wrapper from AdvancedSearch::Querying#advanced_query_groups
# (see app/models/concerns/advanced_search/querying.rb and
# app/models/concerns/attachment/query.rb). Read-only: issues no writes.
class AdvancedSearchGroupScopeBenchmark
  SAMPLE_PUID_COUNT = 90
  SCALE_ROW_COUNT = 3_000_000

  def initialize
    @puids = Sample.order(:id).limit(SAMPLE_PUID_COUNT).pluck(:puid)
  end

  def run
    puts "=== at current seeded scale ==="
    puts "samples table: #{Sample.count} rows, #{SAMPLE_PUID_COUNT} puid filter values\n\n"
    # Warm the page cache with both queries first so neither EXPLAIN run is
    # unfairly penalized by cold-cache disk reads the other query already paid for.
    warm(sample_scope_before, sample_scope_after)
    explain('sample / before: id IN (subquery)', sample_scope_before, runs: 20)
    explain('sample / after: direct WHERE puid IN', sample_scope_after, runs: 20)

    puts "attachments table: #{Attachment.count} rows, 2-group mixed-join OR filter\n\n"
    warm(attachment_scope_before, attachment_scope_after)
    explain('attachment / before: id IN (subquery) per group', attachment_scope_before, runs: 3)
    explain('attachment / after: joined base scope, no subquery', attachment_scope_after, runs: 3)

    Benchmark.ips do |x|
      x.config(time: 5, warmup: 1)
      x.report('sample / before: id IN (subquery)') { sample_scope_before.to_a }
      x.report('sample / after: direct WHERE puid IN') { sample_scope_after.to_a }
      x.report('attachment / before: id IN (subquery) per group') { attachment_scope_before.to_a }
      x.report('attachment / after: joined base scope, no subquery') { attachment_scope_after.to_a }
      x.compare!
    end

    run_at_production_scale
  end

  private

  # The seeded dev dataset (tens of thousands of rows) is small enough that Postgres
  # flattens/optimizes both scope shapes to near-identical plans. Reproduce the
  # production report (which logs this query at high frequency against a much larger
  # samples table) by bulk-loading extra synthetic rows inside a transaction that is
  # always rolled back, so the real dataset is never modified.
  def run_at_production_scale
    ActiveRecord::Base.transaction(requires_new: true) do
      puts "\n=== at production-like scale (extra synthetic rows, rolled back after) ==="
      seed_extra_samples!(SCALE_ROW_COUNT)
      puts "samples table: #{Sample.count} rows (after synthetic load), #{SAMPLE_PUID_COUNT} puid filter values\n\n"

      warm(sample_scope_before, sample_scope_after)
      explain('sample / before: id IN (subquery)', sample_scope_before, runs: 20)
      explain('sample / after: direct WHERE puid IN', sample_scope_after, runs: 20)

      Benchmark.ips do |x|
        x.config(time: 5, warmup: 1)
        x.report('sample / before: id IN (subquery) [at scale]') { sample_scope_before.to_a }
        x.report('sample / after: direct WHERE puid IN [at scale]') { sample_scope_after.to_a }
        x.compare!
      end

      raise ActiveRecord::Rollback
    end
  end

  def seed_extra_samples!(count)
    project_id = Project.first.id
    now = Time.current.iso8601(6)
    sql = ActiveRecord::Base.sanitize_sql_array([ <<~SQL.squish, project_id, now, now, count ])
      INSERT INTO samples (id, project_id, name, puid, created_at, updated_at, metadata, metadata_provenance)
      SELECT gen_random_uuid(), ?, 'bench-sample-' || gs, 'INXT_SAM_BENCH' || lpad(gs::text, 10, '0'),
             ?, ?, '{}'::jsonb, '{}'::jsonb
      FROM generate_series(1, ?) AS gs
    SQL
    ActiveRecord::Base.connection.execute(sql)
    ActiveRecord::Base.connection.execute("ANALYZE samples")
  end

  # Mirrors the regression: AdvancedSearch::Querying#build_group_scope wrapped every
  # group -- even a single simple condition -- in model_class.where(id: group_scope.select(:id)).
  def sample_scope_before
    inner = Sample.where(puid: @puids)
    Sample.where(id: inner.select(:id))
  end

  # Current behaviour: a single group is used directly, no subquery.
  def sample_scope_after
    Sample.where(puid: @puids)
  end

  # Mirrors the pre-fix AdvancedSearch::Querying, where every group (including ones
  # needing Attachment::Query's conditional :file_blob join) was independently wrapped
  # in an id-subquery before being combined with .or, to reconcile incompatible joins.
  def attachment_scope_before
    filename_group = Attachment.joins(:file_blob).where(active_storage_blobs: { filename: "testCSV.csv" })
    metadata_group = Attachment.where.not(metadata: { direction: "reverse" })

    wrapped = [ filename_group, metadata_group ].map { |scope| Attachment.where(id: scope.select(:id)) }
    wrapped.reduce(:or)
  end

  # Current behaviour: group_base_scope always joins :file_blob, so every group is
  # structurally compatible and combines directly via .or with no subquery.
  def attachment_scope_after
    base = Attachment.joins(:file_blob)
    filename_group = base.where(active_storage_blobs: { filename: "testCSV.csv" })
    metadata_group = base.where.not(metadata: { direction: "reverse" })

    [ filename_group, metadata_group ].reduce(:or)
  end

  def warm(*scopes)
    scopes.each { |scope| scope.load }
  end

  def explain(label, scope, runs: 1)
    puts "== #{label} (mean of #{runs} run#{'s' if runs > 1}, cache warm) =="
    puts scope.to_sql if runs == 1
    exec_times = []
    plan_times = []
    runs.times do
      rows = ActiveRecord::Base.connection.execute("EXPLAIN (ANALYZE, BUFFERS) #{scope.to_sql}").to_a
      rows.last(2).each { |row| puts row.values.join } if runs == 1
      exec_times << extract_ms(rows, 'Execution Time')
      plan_times << extract_ms(rows, 'Planning Time')
    end
    puts "Execution Time (ms) per run: #{exec_times.map { |t| t.round(3) }}"
    puts "Mean execution time: #{mean(exec_times).round(3)} ms"
    puts "Planning Time (ms) per run: #{plan_times.map { |t| t.round(3) }}"
    puts "Mean planning time: #{mean(plan_times).round(3)} ms"
    puts
  end

  def extract_ms(rows, prefix)
    rows.find { |row| row.values.first.start_with?(prefix) }&.values&.first.to_s[/[\d.]+/].to_f
  end

  def mean(values)
    values.sum / values.size
  end
end

AdvancedSearchGroupScopeBenchmark.new.run

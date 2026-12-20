# frozen_string_literal: true

require_relative "../config/environment"
require "benchmark/ips"

# Compares route-based namespace traversal queries using case-insensitive route path
# matching (ILIKE, before) against case-sensitive matching (LIKE, after). See
# app/models/namespaces/traversal/route_based.rb, route_based_scopes.rb and Route.inside_path.
#
# The "after" SQL is captured from the real app calls; the "before" SQL is the same
# statements with LIKE rewritten to ILIKE, which is exactly what the code emitted previously.
#
# For each operation it reports per-run and mean planning/execution times from
# EXPLAIN (ANALYZE, BUFFERS) and, with statistics, an end-to-end Benchmark.ips comparison.
#
# Each dataset is measured with planner statistics (after ANALYZE) and without them
# (pg_statistic wiped, mimicking a freshly loaded, never-analyzed database such as the
# per-worker CI test databases; requires a superuser connection). Everything, including the
# synthetic production-scale hierarchy, runs inside a transaction that is rolled back.
#
#   bin/rails runner benchmark/route_based_traversal_benchmark.rb
#   DATABASE_URL=postgres://user:pass@localhost:5432/<db> bin/rails runner benchmark/route_based_traversal_benchmark.rb
class RouteBasedTraversalBenchmark
  STATEMENT_TIMEOUT = "60s"
  SLOW_RUN_MS = 5_000
  EXPLAIN_RUNS = 10
  EXPLAIN_RUNS_WITHOUT_STATISTICS = 3
  SYNTHETIC_ROOT = "bench-g1"

  def run
    puts "database collation: #{connection.select_value('SELECT datcollate FROM pg_database WHERE datname = current_database()')}"

    ActiveRecord::Base.uncached do
      connection.transaction do
        connection.execute("SET LOCAL statement_timeout = '#{STATEMENT_TIMEOUT}'")

        measure("seeded data", largest_top_level_group)
        seed_synthetic_hierarchy!
        measure("synthetic production-like data", Group.find_by_full_path(SYNTHETIC_ROOT))

        raise ActiveRecord::Rollback
      end
    end
  end

  private

  def connection
    ActiveRecord::Base.connection
  end

  def measure(label, group)
    connection.execute("ANALYZE")
    puts "\n=== #{label}: #{Route.count} routes, #{Namespace.count} namespaces, group #{group.full_path} ==="

    after = capture_operations(group)
    before = after.transform_values { |sqls| sqls.map { |sql| sql.gsub(/\bLIKE\b/, "ILIKE") } }

    report("with planner statistics", before, after, ips: true)
    report("without planner statistics", before, after, ips: false) if wipe_statistics!
  end

  # Runs each app-level operation once and records the SQL it emits, with binds inlined.
  def capture_operations(group)
    user = Member.where(namespace: group, access_level: Member::AccessLevel::OWNER).first&.user
    project_namespace = Namespaces::ProjectNamespace.where(parent_id: group.self_and_descendant_ids).order(:id).last

    operations = {
      "Group#aggregated_samples_count" => -> { group.aggregated_samples_count },
      "group.self_and_descendants" => -> { group.self_and_descendants.load },
      "Group.where(id:).self_and_descendants" => -> { Group.where(id: group.id).self_and_descendants.load },
      "project_namespace.self_and_ancestors" => -> { project_namespace&.self_and_ancestors&.load },
      "Group#metadata_fields" => -> { group.metadata_fields }
    }
    if user
      operations["ProjectPolicy group_projects"] = lambda {
        ProjectPolicy.new(user:).apply_scope(Project.all, type: :relation, name: :group_projects,
                                                            scope_options: { group: }).load
      }
    end

    operations.transform_values { |operation| capture_sql { operation.call } }
  end

  def capture_sql
    statements = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      next if %w[SCHEMA TRANSACTION].include?(payload[:name])

      binds = payload[:type_casted_binds]
      binds = binds.call if binds.respond_to?(:call)
      sql = payload[:sql].dup
      Array(binds).each_with_index.reverse_each { |value, index| sql.gsub!(/\$#{index + 1}(?!\d)/, connection.quote(value)) }
      statements << sql
    end
    yield
    statements
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end

  def report(label, before, after, ips:)
    puts "\n-- #{label} --\n\n"
    runs = ips ? EXPLAIN_RUNS : EXPLAIN_RUNS_WITHOUT_STATISTICS
    after.each_key do |operation|
      # Warm the page cache with both variants first so neither EXPLAIN run is unfairly
      # penalized by cold-cache reads the other already paid for. Skipped without statistics,
      # where a single pathological run can take tens of seconds.
      warm(before[operation], after[operation]) if ips
      explain("#{operation} / before ILIKE", before[operation], runs:, cache_warm: ips)
      explain("#{operation} / after LIKE", after[operation], runs:, cache_warm: ips)
    end
    return unless ips

    after.each_key do |operation|
      Benchmark.ips do |x|
        x.config(time: 5, warmup: 1)
        x.report("#{operation} / before ILIKE") { execute_all(before[operation]) }
        x.report("#{operation} / after LIKE") { execute_all(after[operation]) }
        x.compare!
      end
    end
  end

  def warm(*statement_sets)
    statement_sets.each { |statements| execute_all(statements) }
  end

  def execute_all(statements)
    statements.each { |sql| connection.select_all(sql) }
  end

  # An operation may issue several statements; each run sums their planning/execution times.
  def explain(label, statements, runs: 1, cache_warm: true)
    exec_times = []
    plan_times = []
    runs.times do
      planning, execution = explain_statements(statements)
      plan_times << planning
      exec_times << execution
      break if execution > SLOW_RUN_MS # don't repeat pathological plans
    end
    puts "== #{label} (mean of #{exec_times.size} run#{'s' if exec_times.size > 1}#{', cache warm' if cache_warm}) =="
    puts "Execution Time (ms) per run: #{exec_times.map { |t| round_ms(t) }}"
    puts "Mean execution time: #{round_ms(mean(exec_times))} ms"
    puts "Planning Time (ms) per run: #{plan_times.map { |t| round_ms(t) }}"
    puts "Mean planning time: #{round_ms(mean(plan_times))} ms"
    puts
  end

  def explain_statements(statements)
    connection.transaction(requires_new: true) do
      statements.reduce([ 0.0, 0.0 ]) do |(planning, execution), sql|
        rows = connection.execute("EXPLAIN (ANALYZE, BUFFERS) #{sql}").to_a
        [ planning + extract_ms(rows, "Planning Time"), execution + extract_ms(rows, "Execution Time") ]
      end
    end
  rescue ActiveRecord::QueryCanceled
    [ 0.0, Float::INFINITY ]
  end

  def extract_ms(rows, prefix)
    rows.find { |row| row.values.first.start_with?(prefix) }&.values&.first.to_s[/[\d.]+/].to_f
  end

  def mean(values)
    values.sum / values.size
  end

  def round_ms(value)
    value.finite? ? value.round(3) : "> #{STATEMENT_TIMEOUT}"
  end

  # Mimics a database whose tables were loaded but never analyzed (rolled back afterwards).
  def wipe_statistics!
    connection.transaction(requires_new: true) do
      connection.execute(<<~SQL.squish)
        DELETE FROM pg_statistic WHERE starelid IN (SELECT oid FROM pg_class WHERE relnamespace = 'public'::regnamespace)
      SQL
      connection.execute(<<~SQL.squish)
        UPDATE pg_class SET reltuples = -1, relpages = 0 WHERE relnamespace = 'public'::regnamespace
      SQL
    end
    true
  rescue ActiveRecord::StatementInvalid => e
    puts "\n-- skipping 'without planner statistics' (needs a superuser connection): #{e.message.lines.first}"
    false
  end

  def largest_top_level_group
    Group.where(parent_id: nil).max_by { |group| group.self_and_descendant_ids.count }
  end

  # 50 top-level groups x 10 subgroups x 5 sub-subgroups (3,050 groups), 4 projects per
  # sub-subgroup and 2 per subgroup (11,000 projects), one route per namespace, ~5,100
  # namespace_group_links sharing projects/groups across top-level groups, and an owner
  # membership on the benchmarked root group.
  def seed_synthetic_hierarchy! # rubocop:disable Metrics/MethodLength
    owner_id = User.order(:email).pick(:id)
    connection.execute(ActiveRecord::Base.sanitize_sql_array([ <<~SQL, { owner_id:, root: SYNTHETIC_ROOT } ]))
      CREATE TEMP TABLE bench_ns (id uuid, parent_id uuid, type text, path text, full_path text, lvl int) ON COMMIT DROP;
      INSERT INTO bench_ns SELECT gen_random_uuid(), NULL, 'Group', 'bench-g' || t, 'bench-g' || t, 0 FROM generate_series(1, 50) t;
      INSERT INTO bench_ns SELECT gen_random_uuid(), p.id, 'Group', 'sub' || s, p.full_path || '/sub' || s, 1
        FROM bench_ns p, generate_series(1, 10) s WHERE p.lvl = 0;
      INSERT INTO bench_ns SELECT gen_random_uuid(), p.id, 'Group', 'leaf' || s, p.full_path || '/leaf' || s, 2
        FROM bench_ns p, generate_series(1, 5) s WHERE p.lvl = 1;
      INSERT INTO bench_ns SELECT gen_random_uuid(), p.id, 'Project', 'proj' || s, p.full_path || '/proj' || s, p.lvl + 1
        FROM bench_ns p, generate_series(1, 4) s WHERE p.lvl = 2 AND p.type = 'Group';
      INSERT INTO bench_ns SELECT gen_random_uuid(), p.id, 'Project', 'proj' || s, p.full_path || '/proj' || s, p.lvl + 1
        FROM bench_ns p, generate_series(1, 2) s WHERE p.lvl = 1 AND p.type = 'Group';

      INSERT INTO namespaces (id, parent_id, type, name, path, puid, owner_id, created_at, updated_at)
      SELECT id, parent_id, type, path, path, 'BENCH_' || replace(id::text, '-', ''), :owner_id, now(), now() FROM bench_ns;
      INSERT INTO routes (path, name, source_type, source_id, created_at, updated_at)
      SELECT full_path, full_path, 'Namespace', id, now(), now() FROM bench_ns;
      INSERT INTO projects (namespace_id, creator_id, samples_count, created_at, updated_at)
      SELECT id, :owner_id, (random() * 50)::int, now(), now() FROM bench_ns WHERE type = 'Project';

      INSERT INTO namespace_group_links (group_id, namespace_id, namespace_type, group_access_level, created_at, updated_at)
      SELECT g.id, p.id, 'Project', 30, now(), now()
      FROM bench_ns g CROSS JOIN LATERAL (
        SELECT id FROM bench_ns WHERE type = 'Project' AND full_path NOT LIKE split_part(g.full_path, '/', 1) || '/%'
        ORDER BY md5(id::text || g.id::text) LIMIT 10) p
      WHERE g.type = 'Group' AND g.lvl = 1;
      INSERT INTO namespace_group_links (group_id, namespace_id, namespace_type, group_access_level, created_at, updated_at)
      SELECT g.id, s.id, 'Group', 30, now(), now()
      FROM bench_ns g CROSS JOIN LATERAL (
        SELECT id FROM bench_ns WHERE type = 'Group' AND lvl = 1 AND full_path NOT LIKE split_part(g.full_path, '/', 1) || '/%'
        ORDER BY md5(id::text || g.id::text) LIMIT 2) s
      WHERE g.type = 'Group' AND g.lvl = 0;

      INSERT INTO members (user_id, namespace_id, created_by_id, access_level, created_at, updated_at)
      SELECT :owner_id, id, :owner_id, 50, now(), now() FROM bench_ns WHERE full_path = :root;
    SQL
  end
end

RouteBasedTraversalBenchmark.new.run

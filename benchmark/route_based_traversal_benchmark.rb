# frozen_string_literal: true

require_relative "../config/environment"
require "benchmark/ips"

# Compares route-based namespace traversal queries before and after they were made index-friendly
# (app/models/namespaces/traversal/route_based.rb, route_based_scopes.rb and Route.inside_path):
#
# - Before: every route path match used ILIKE (no btree index can serve it), including the class-level
#   self_and_descendants join, descendant_routes.path ILIKE CONCAT(routes.path, '/%'), which compares
#   every input route with every route.
# - After: case-sensitive LIKE (with `_` escaped) and `=` for a namespace's own path, served by
#   index_routes_on_path_pattern under any collation; the descendants join is the byte-wise range
#   path ~>=~ routes.path || '/' AND path ~<~ routes.path || '0', one index range scan per input route.
#
# The "after" SQL is captured from the real app calls; the "before" SQL is the same statements
# rewritten (see before_sql) into exactly what the previous code emitted.
#
# Before measuring each dataset, a parity check runs the before and after descendants queries for
# every namespace on its own (including soft-deleted ones) and for multi-namespace inputs (all groups,
# top-level groups, subgroups, project and user namespaces, each group's subtree and the
# NamespaceGroupLink-shared namespaces of each subtree, as used by Group#aggregated_samples_count and
# ProjectPolicy group_projects); any difference in the returned ids raises.
#
# For each operation it reports per-run and mean planning/execution times from
# EXPLAIN (ANALYZE, BUFFERS) and an end-to-end Benchmark.ips comparison.
#
# Each dataset is measured with up-to-date planner statistics (after ANALYZE). Everything,
# including the synthetic production-scale hierarchy, runs inside a transaction that is rolled back.
#
#   bin/rails runner benchmark/route_based_traversal_benchmark.rb
#   DATABASE_URL=postgres://user:pass@localhost:5432/<db> bin/rails runner benchmark/route_based_traversal_benchmark.rb
class RouteBasedTraversalBenchmark
  STATEMENT_TIMEOUT = "60s"
  SLOW_RUN_MS = 5_000
  EXPLAIN_RUNS = 10
  SYNTHETIC_ROOT = "bench-g1"
  RANGE_JOIN = %q("descendant_routes"."path" ~>=~ CONCAT("routes"."path", '/') AND ) +
               %q("descendant_routes"."path" ~<~ CONCAT("routes"."path", '0') AND "descendant_routes"."deleted_at" IS NULL)
  LIKE_JOIN = %q("descendant_routes"."path" LIKE CONCAT("routes"."path", '/%'))

  def run
    $stdout.sync = true # stream progress when output is redirected to a file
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
    check_parity!(label)

    after = capture_operations(group)
    before = after.transform_values { |sqls| sqls.map { |sql| before_sql(sql) } }

    report(before, after)
  end

  # Rewrites an emitted ("after") statement into exactly what the previous code emitted.
  def before_sql(sql)
    sql.gsub(RANGE_JOIN) { LIKE_JOIN }
       .gsub(/REPLACE\(("\w+"\."path"), '_', '\\_'\)/, '\1')
       .gsub("\\_", "_")
       .gsub(/\("routes"\."path" = ('[^']*') OR "routes"\."path" LIKE /, '("routes"."path" ILIKE \1 OR "routes"."path" LIKE ')
       .gsub(/\bLIKE\b/, "ILIKE")
  end

  # Runs each app-level operation once and records the SQL it emits, with binds inlined.
  def capture_operations(group)
    operations(group).transform_values { |operation| capture_sql { operation.call } }
  end

  def operations(group) # rubocop:disable Metrics/MethodLength
    user = Member.where(namespace: group, access_level: Member::AccessLevel::OWNER).first&.user
    project_namespace = Namespaces::ProjectNamespace.where(parent_id: group.self_and_descendant_ids).order(:id).last
    shared = Namespace.where(id: NamespaceGroupLink.where(group_id: group.self_and_descendant_ids).select(:namespace_id))

    operations = {
      "Group#aggregated_samples_count" => -> { group.aggregated_samples_count },
      "group.self_and_descendants" => -> { group.self_and_descendants.load },
      "Group.where(id:).self_and_descendants" => -> { Group.where(id: group.id).self_and_descendants.load },
      "shared namespaces.self_and_descendants" => -> { shared.self_and_descendants.load },
      "project_namespace.self_and_ancestors" => -> { project_namespace&.self_and_ancestors&.load },
      "Group#metadata_fields" => -> { group.metadata_fields }
    }
    return operations unless user

    operations.merge(
      "ProjectPolicy group_projects" => lambda {
        ProjectPolicy.new(user:).apply_scope(Project.all, type: :relation, name: :group_projects,
                                                            scope_options: { group: }).load
      },
      "SamplePolicy namespace_samples" => lambda {
        SamplePolicy.new(user:).apply_scope(Sample.all, type: :relation, name: :namespace_samples,
                                                        scope_options: { namespace: group }).count
      },
      "NamespacePolicy relation" => -> { NamespacePolicy.new(user:).apply_scope(Namespace.all, type: :relation).load },
      "GroupPolicy public_groups" => lambda {
        GroupPolicy.new(user:).apply_scope(Group.all, type: :relation, name: :public_groups).load
      }
    )
  end

  def check_parity!(label)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    inputs = parity_inputs
    mismatches = inputs.filter_map do |input_label, relation|
      after = relation.self_and_descendant_ids.to_sql
      before = before_sql(after)
      raise "parity: #{input_label} SQL does not contain the range join" if before == after

      after_ids = connection.select_values(after).sort
      before_ids = connection.select_values(before).sort
      "#{input_label}: before #{before_ids.size} ids, after #{after_ids.size} ids" unless after_ids == before_ids
    end
    elapsed = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).round(1)
    raise "parity check failed on #{label}:\n#{mismatches.join("\n")}" if mismatches.any?

    puts "parity: #{inputs.size} inputs, before and after identical (#{elapsed}s)"
  end

  def parity_inputs
    inputs = {
      "empty" => Namespace.where(id: []),
      "all groups" => Group.all,
      "all namespaces" => Namespace.all,
      "all namespaces with deleted" => Namespace.with_deleted,
      "top-level groups" => Group.where(parent_id: nil),
      "subgroups" => Group.where.not(parent_id: nil),
      "project namespaces" => Namespaces::ProjectNamespace.all,
      "user namespaces" => Namespaces::UserNamespace.all,
      "all shared namespaces" => Namespace.where(id: NamespaceGroupLink.select(:namespace_id))
    }
    Group.find_each do |group|
      inputs["#{group.full_path} subtree"] = Namespace.where(id: group.self_and_descendant_ids)
      inputs["shared with #{group.full_path} subtree"] =
        Namespace.where(id: NamespaceGroupLink.where(group_id: group.self_and_descendant_ids).select(:namespace_id))
    end
    Namespace.with_deleted.find_each { |namespace| inputs[namespace.id] = Namespace.with_deleted.where(id: namespace.id) }
    inputs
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

  def report(before, after)
    puts
    after.each_key do |operation|
      # Warm the page cache with both variants first so neither EXPLAIN run is unfairly
      # penalized by cold-cache reads the other already paid for.
      warm(before[operation], after[operation])
      explain("#{operation} / before", before[operation], runs: EXPLAIN_RUNS)
      explain("#{operation} / after", after[operation], runs: EXPLAIN_RUNS)
    end

    after.each_key do |operation|
      Benchmark.ips do |x|
        x.config(time: 5, warmup: 1)
        x.report("#{operation} / before") { execute_all(before[operation]) }
        x.report("#{operation} / after") { execute_all(after[operation]) }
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
  def explain(label, statements, runs: 1)
    exec_times = []
    plan_times = []
    runs.times do
      planning, execution = explain_statements(statements)
      plan_times << planning
      exec_times << execution
      break if execution > SLOW_RUN_MS # don't repeat pathological plans
    end
    puts "== #{label} (mean of #{exec_times.size} run#{'s' if exec_times.size > 1}, cache warm) =="
    puts "Execution Time (ms) per run: #{exec_times.map { |t| round_ms(t) }}"
    puts "Mean execution time: #{round_ms(mean(exec_times))} ms"
    puts "Planning Time (ms) per run: #{plan_times.map { |t| round_ms(t) }}"
    puts "Mean planning time: #{round_ms(mean(plan_times))} ms"
    puts
  end

  def explain_statements(statements)
    connection.transaction(requires_new: true) do
      statements.reduce([ 0.0, 0.0 ]) do |(planning, execution), sql|
        output = connection.explain(sql, [], [ :analyze, :buffers ])
        [ planning + extract_ms(output, "Planning Time"), execution + extract_ms(output, "Execution Time") ]
      end
    end
  rescue ActiveRecord::QueryCanceled
    [ 0.0, Float::INFINITY ]
  end

  def extract_ms(explain_output, prefix)
    explain_output[/#{prefix}: ([\d.]+) ms/, 1].to_f
  end

  def mean(values)
    values.sum / values.size
  end

  def round_ms(value)
    value.finite? ? value.round(3) : "> #{STATEMENT_TIMEOUT}"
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

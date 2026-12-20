# frozen_string_literal: true

# Test databases are recreated and fixtures inserted at worker start, so Postgres
# has no planner statistics until autovacuum's autoanalyze eventually runs. Until
# then, queries like Group#aggregated_samples_count (routes ILIKE descendant join)
# get pathological plans that take tens of seconds to minutes, which hangs early
# system tests in CI. Analyzing right after fixtures are inserted avoids that.
module AnalyzeAfterFixtureLoad
  private

  def insert(fixture_sets, connection_pool)
    super
    connection_pool.with_connection { |conn| conn.execute("ANALYZE") }
  end
end

ActiveRecord::FixtureSet.singleton_class.prepend(AnalyzeAfterFixtureLoad)

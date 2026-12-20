# frozen_string_literal: true

# Test databases are recreated and fixtures inserted at worker start, so Postgres
# has no planner statistics until autovacuum's autoanalyze eventually runs. Until
# then, queries like Group#aggregated_samples_count (routes ILIKE descendant join)
# get pathological plans that take tens of seconds to minutes, which hangs early
# system tests in CI. Analyzing right after fixtures are inserted avoids that.
module AnalyzeAfterFixtureLoad
  def create_fixtures(fixtures_directories, fixture_set_names, class_names = {}, config = ActiveRecord::Base)
    pool = config.connection_pool
    inserting = Array(fixture_set_names).any? { |name| !fixture_is_cached?(pool, name.to_s) }

    super.tap do
      pool.with_connection { |conn| conn.execute("ANALYZE") } if inserting
    end
  end
end

ActiveRecord::FixtureSet.singleton_class.prepend(AnalyzeAfterFixtureLoad)

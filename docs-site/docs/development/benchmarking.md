---
sidebar_position: 4
id: benchmarking
title: Release Benchmarks
---

`bin/benchmark` compares the performance of two IRIDA Next releases on the same machine and the same data. It is meant to be run before each release. It reports results and never fails a build.

It covers four suites:

| Suite     | What it measures                                                                                                                                                                                                                                  |
| --------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `queries` | Database performance of scopes and queries: dashboards, sample search and advanced search, namespace hierarchy, policies, workflow executions, GraphQL. Each query is also run through `EXPLAIN (ANALYZE, BUFFERS)`, so plan changes are flagged. |
| `http`    | End-to-end requests against a real Puma server: dashboards, group/project pages, sample tables and search, sample tabs, workflow executions, data exports, GraphQL. Lazy turbo-frames are fetched too.                                            |
| `browser` | Headless Chromium (Playwright) user flows, timed until every visible turbo-frame has loaded.                                                                                                                                                      |
| `imports` | Sample and metadata spreadsheet imports (CSV and XLSX), run the way the import dialogs run them. Also records peak RSS and SQL query count.                                                                                                       |

## Running a comparison

Start the shared services (`devenv up -d` in the main checkout), then run:

```bash
bin/benchmark compare v0.9.0 v0.10.0                 # large profile (~1M samples)
bin/benchmark compare HEAD~1 HEAD --profile tiny     # quick check while developing
```

For each ref, the harness:

1. Checks out the ref into `tmp/benchmarks/checkouts/<sha>` (a detached git worktree) and copies the current `benchmark/` harness into it. This lets older releases be benchmarked with the same cases. It then runs `bundle install`, `pnpm install` and `assets:precompile`.
2. Generates the data profile on the **baseline** release and runs `VACUUM ANALYZE`, then dumps it to `tmp/benchmarks/dumps/` (reused while the profile and generator are unchanged; delete the directory to free the space).
3. For each release, restores the dump into a fresh database and runs the release's migrations. The candidate's migration time is reported. It then runs `ANALYZE` again so the planner has fresh statistics.
4. Runs the suites in interleaved rounds (`--rounds`, with alternating order) to reduce drift. Each import case runs once per round on its own throw-away copy of the database.
5. Writes `baseline.json`, `candidate.json`, `report.json` and `report.md` to `tmp/benchmarks/<timestamp>/` (or `--out-dir`).

A case is reported as slower or faster only when its p50 changes by more than `--threshold` percent (default 10) **and** by more than `--noise-floor` ms (default 5). Query plans whose shape changed are flagged regardless of timing.

Useful options:

- `--only queries,http`: run a subset of suites.
- `--filter 'samples\.'`: run only cases whose key matches the regular expression.
- `--features flag_a,flag_b`: enable Flipper flags in both releases.
- `--keep`: keep the benchmark databases for inspection.

Other commands:

```bash
bin/benchmark run v0.10.0 --profile tiny --out tmp/v0.10.0.json   # one release, JSON only
bin/benchmark report baseline.json candidate.json --out report.md # re-render a report
bin/benchmark data v0.9.0 --profile large                         # build the data dump only
bin/benchmark clean                                               # drop benchmark databases and checkouts
```

## Data profiles

Profiles live in `benchmark/config/profiles.yml`:

- **`large`**: roughly 1M samples with skewed distributions. It includes one very large group and project, deep group hierarchies, group links, dense metadata, attachments, workflow executions and activity. Imports go up to 100k rows.
- **`tiny`**: a few thousand samples, for developing the harness itself.

Data is generated deterministically from the profile's `seed` by `benchmark/app/release_benchmark/data_plan.rb` (what exists) and `data_generator.rb` (bulk inserts). Three personas are used in the cases:

- `owner`: owns the large group.
- `heavy`: a member of many namespaces.
- `light`: has few memberships.

## Adding cases

Cases are plain Ruby files under `benchmark/suites/<suite>/`:

```ruby
module ReleaseBenchmark
  query("samples.project.by_name", requires: -> { Sample.respond_to?(:search_by_name) }) do |ctx|
    ctx.paginated(ctx.huge_project.samples.where(name: "P0-0000123"), page: 1, limit: 20)
  end

  http_flow("project.samples.index", persona: :owner) do |ctx, session|
    session.get("/#{escape_path(ctx.huge_project.full_path)}/-/samples")
  end
end
```

Listings need to be measured page by page as well as without limits. `paginated_query` registers `.sort_<column>_<direction>.page_first` and `.page_last` cases (the count plus one page) for each sort:

```ruby
paginated_query("scopes.project.manageable", sorts: [ "name asc", "updated_at desc" ]) do |ctx, sort|
  ctx.sorted(ctx.policy_scope(ProjectPolicy, ctx.user(:heavy), Project, as: :manageable), sort)
end
```

Cover every sort column the UI or API offers, in one direction each. Policy scopes (`queries/scopes.rb`) have both an unlimited `.all` case and sorted pages. GraphQL connections (`queries/graphql.rb`) have first, deep-cursor and last page cases, both in the default order and for each `orderBy` field.

A case whose `requires:` lambda returns false, or raises `NameError`/`NoMethodError`, is reported as skipped. This keeps cases for new features from failing on older releases. Keep case keys stable: results are matched by key across releases.

## Caveats

- The benchmark runs in a separate `benchmark` Rails environment (`config/environments/benchmark.rb`). It uses production settings over plain HTTP, and logs to `log/benchmark.log`. Background jobs are enqueued but not run, so they cannot skew measurements.
- Each checkout uses the Ruby and Node versions from your current devenv shell. A release that needs a different Ruby version prints a warning. Benchmark releases with matching runtimes.
- Timings are only comparable on the same machine. Close other heavy processes and avoid running two benchmarks at once.

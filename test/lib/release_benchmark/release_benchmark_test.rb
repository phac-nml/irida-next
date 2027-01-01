# frozen_string_literal: true

require "test_helper"
require "yaml"
require Rails.root.join("benchmark/lib/release_benchmark/results").to_s
require Rails.root.join("benchmark/lib/release_benchmark/report").to_s
require Rails.root.join("benchmark/lib/release_benchmark/plan_fingerprint").to_s
require Rails.root.join("benchmark/app/release_benchmark/data_plan").to_s

class ReleaseBenchmarkTest < ActiveSupport::TestCase
  def result_case(samples, status: "ok", fingerprint: nil)
    entry = { "suite" => "queries", "status" => status, "samples" => samples }
    entry["explain"] = { "fingerprint" => fingerprint } if fingerprint
    ReleaseBenchmark::Results.restat(entry)
  end

  def report_for(base_case, cand_case, key: "queries/case")
    ReleaseBenchmark::Report.new({ "cases" => { key => base_case }.compact },
                                 { "cases" => { key => cand_case }.compact },
                                 threshold_pct: 10, noise_floor_ms: 5)
  end

  test "stats interpolate percentiles and handle empty samples" do
    stats = ReleaseBenchmark::Stats.summarize([ 10, 1, 2, 3, 4, 5, 6, 7, 8, 9 ])

    assert_equal 5.5, stats["p50"]
    assert_in_delta 9.55, stats["p95"]
    assert_equal 1.0, stats["min"]
    assert_equal({ "n" => 0 }, ReleaseBenchmark::Stats.summarize([]))
  end

  test "merging rounds pools samples and flags plans that differ between rounds" do
    merged = ReleaseBenchmark::Results.merge([
      { "cases" => { "queries/a" => result_case([ 1, 2 ], status: "error", fingerprint: "x") } },
      { "cases" => { "queries/a" => result_case([ 3, 4 ], fingerprint: "y") } }
    ])
    entry = merged["cases"]["queries/a"]

    assert_equal 2, merged["rounds"]
    assert_equal [ 1, 2, 3, 4 ], entry["samples"]
    assert_equal 2.5, entry["stats"]["p50"]
    assert_equal "ok", entry["status"]
    assert entry["explain"]["unstable_plan"]
  end

  test "a regression needs both the percentage threshold and the noise floor" do
    assert_equal :regression, report_for(result_case([ 100 ]), result_case([ 120 ])).rows.first.verdict
    assert_equal :improvement, report_for(result_case([ 100 ]), result_case([ 80 ])).rows.first.verdict
    assert_equal :unchanged, report_for(result_case([ 100 ]), result_case([ 109 ])).rows.first.verdict
    assert_equal :unchanged, report_for(result_case([ 10 ]), result_case([ 14 ])).rows.first.verdict
  end

  test "status verdicts cover new, removed, errored and changed-plan cases" do
    assert_equal :new, report_for(nil, result_case([ 1 ])).rows.first.verdict
    assert_equal :removed, report_for(result_case([ 1 ]), nil).rows.first.verdict
    assert_equal :error, report_for(result_case([ 1 ]), result_case([], status: "timeout")).rows.first.verdict

    row = report_for(result_case([ 100 ], fingerprint: "a"), result_case([ 101 ], fingerprint: "b")).rows.first
    assert row.plan_changed
    assert_includes report_for(result_case([ 100 ]), result_case([ 200 ])).to_markdown, "queries/case"
  end

  test "plan fingerprints ignore costs and timings but not plan shape" do
    plan = lambda do |index, rows|
      [ { "Plan" => { "Node Type" => "Index Scan", "Relation Name" => "samples", "Index Name" => index,
                      "Actual Rows" => rows, "Total Cost" => rows * 2.5 } } ]
    end

    assert_equal ReleaseBenchmark::PlanFingerprint.call(plan.call("idx_a", 10)),
                 ReleaseBenchmark::PlanFingerprint.call(plan.call("idx_a", 9000))
    assert_not_equal ReleaseBenchmark::PlanFingerprint.call(plan.call("idx_a", 10)),
                     ReleaseBenchmark::PlanFingerprint.call(plan.call("idx_b", 10))
  end

  test "the data plan is deterministic for a profile" do
    profile = YAML.load_file(Rails.root.join("benchmark/config/profiles.yml")).fetch("tiny")
    first = ReleaseBenchmark::DataPlan.new(profile)
    second = ReleaseBenchmark::DataPlan.new(profile)

    assert_equal first.projects.map(&:to_h), second.projects.map(&:to_h)
    assert_equal first.memberships.map(&:to_h), second.memberships.map(&:to_h)
    assert_equal profile["samples"], first.total_samples
    assert_equal ReleaseBenchmark::DataPlan::HUGE_GROUP_PATH, first.huge_group.full_path
  end
end

# frozen_string_literal: true

require "test_helper"
require Rails.root.join("bin/worktree_setup").to_s

class WorktreeSetupTest < ActiveSupport::TestCase
  MAIN_PORTS = WorktreeSetup::DEFAULT_PORTS

  test "db_suffix sanitizes the worktree name" do
    assert_equal "_feature_x_y", WorktreeSetup.db_suffix("Feature-X.y")
    assert_equal "_worktree", WorktreeSetup.db_suffix("---")
  end

  test "db_suffix truncates long names with a hash so every database name fits Postgres's limit" do
    long_a = WorktreeSetup.db_suffix("a-very-long-worktree-name-that-goes-on-and-on")
    long_b = WorktreeSetup.db_suffix("a-very-long-worktree-name-that-goes-on-and-on-too")

    assert_match(/\A_a_very_long_worktree_n_[0-9a-f]{8}\z/, long_a)
    assert_not_equal long_a, long_b
    assert_operator "irida_next_cable_development#{long_a}_99".bytesize, :<=, 63
  end

  test "main_ports uses the main checkout's overrides, ignoring any bin/worktree block" do
    contents = <<~NIX
      { lib, ... }:
      {
      #{WorktreeSetup.override_block(index: 3, name: "x", main_ports: MAIN_PORTS, isolated: true)}
        services.postgres.port = 6000;
      }
    NIX

    assert_equal MAIN_PORTS, WorktreeSetup.main_ports(WorktreeSetup::DEFAULT_LOCAL_NIX)
    assert_equal({ postgres: 6000, sapporo: 1122, vnu: 8888, rails: 3000 }, WorktreeSetup.main_ports(contents))
  end

  test "main_ports reads the vnu service port and the older vnu process port form" do
    [ "services.vnu.port = lib.mkForce 9000;\n", "processes.vnu.ports.http.allocate = 9000;\n" ].each do |contents|
      assert_equal({ postgres: 5432, sapporo: 1122, vnu: 9000, rails: 3000 }, WorktreeSetup.main_ports(contents))
    end
  end

  test "shared block disables local services and points at the main checkout's" do
    block = WorktreeSetup.override_block(index: 2, name: "feat", isolated: false,
                                         main_ports: { postgres: 6000, sapporo: 2000, vnu: 9000, rails: 4000 })

    assert_includes block, "services.postgres.enable = lib.mkForce false;"
    assert_includes block, "services.vnu.enable = lib.mkForce false;"
    assert_includes block, "services.sapporo.enable = lib.mkForce false;"
    assert_not_includes block, "processes."
    assert_includes block, %(env.DB_PORT = lib.mkForce "6000";)
    assert_includes block, %(env.GA4GH_WES_URL = lib.mkForce "http://localhost:2000";)
    assert_includes block, %(env.VALIDATOR_PORT = lib.mkForce "9000";)
    assert_includes block, %(env.DB_SUFFIX = lib.mkForce "_feat";)
    assert_includes block, %(env.WEB_PORT = lib.mkForce "4020";)
  end

  test "isolated block offsets the main checkout's ports" do
    block = WorktreeSetup.override_block(index: 2, name: "feat", main_ports: MAIN_PORTS, isolated: true)

    assert_includes block, "services.postgres.port = lib.mkForce 5452;"
    assert_includes block, "services.sapporo.port = lib.mkForce 1142;"
    assert_includes block, "services.vnu.port = lib.mkForce 8908;"
    assert_includes block, %(env.WEB_PORT = lib.mkForce "3020";)
    assert_not_includes block, "DB_SUFFIX"
  end

  test "apply_overrides injects once, then replaces the block in place, including the old port-override block" do
    old_block = <<~NIX
      # --- bin/worktree: port overrides for worktree #1 (feat) ---
      services.postgres.port = lib.mkForce 5442;
      # --- end bin/worktree overrides ---
    NIX
    shared = WorktreeSetup.override_block(index: 1, name: "feat", main_ports: MAIN_PORTS, isolated: false)
    original = "{ pkgs, ... }:\n\n{\n  env.FOO = \"1\";\n}\n"

    injected = WorktreeSetup.apply_overrides(original, old_block)
    assert_equal "{ lib, pkgs, ... }:\n\n{\n#{old_block}\n  env.FOO = \"1\";\n}\n", injected

    converted = WorktreeSetup.apply_overrides(injected, shared)
    assert_equal "{ lib, pkgs, ... }:\n\n{\n#{shared}\n  env.FOO = \"1\";\n}\n", converted
    assert_equal converted, WorktreeSetup.apply_overrides(converted, shared)
  end

  test "database_names_for_suffix only matches this suffix's dev/test databases, sparing other worktrees'" do
    names = %w[
      irida_next_development irida_next_test irida_next_development_feat irida_next_jobs_test_feat
      irida_next_cable_development_feat irida_next_test_feat_3 irida_next_development_feat_two
      irida_next_test_feat_2 irida_next_test_feat_2_1 postgres
    ]

    assert_equal %w[irida_next_development_feat irida_next_jobs_test_feat irida_next_cable_development_feat
                    irida_next_test_feat_3],
                 WorktreeSetup.database_names_for_suffix(names, "_feat", %w[_feat_2])
    assert_raises(ArgumentError) { WorktreeSetup.database_names_for_suffix(names, "") }
  end

  test "db_suffix prefixes digit-led names so they can't collide with the main checkout's parallel test databases" do
    assert_equal "_wt_3", WorktreeSetup.db_suffix("3")
    assert_equal "_wt_2785_fix", WorktreeSetup.db_suffix("2785-fix")
  end

  test "orphan_databases finds removed worktrees' databases and keeps live, main, and production ones" do
    names = %w[
      irida_next_development_gone irida_next_jobs_test_gone_2 irida_next_cable_test_gone
      irida_next_development_live irida_next_test_live_3
      irida_next_development irida_next_test irida_next_test_3 irida_next_jobs_test_12 irida_next_cable_test_1
      irida_next_production irida_next_jobs_production irida_next_production_gone
      irida_next_development_Gone irida_next_testing_gone other_app_development_gone postgres
    ]

    assert_equal %w[irida_next_development_gone irida_next_jobs_test_gone_2 irida_next_cable_test_gone],
                 WorktreeSetup.orphan_databases(names, %w[_live])
  end
end

# frozen_string_literal: true

require "test_helper"
require "open3"
require "tmpdir"
require Rails.root.join("bin/worktree_setup").to_s

class WorktreeSetupProvisioningTest < ActiveSupport::TestCase
  PRIMARY_LOCAL_NIX = <<~NIX
    { lib, pkgs, ... }:

    {
      env.PARALLEL_WORKERS = "4";
    }
  NIX

  setup do
    @tmp = File.realpath(Dir.mktmpdir)
    @primary = File.join(@tmp, "primary")
    @worktree = File.join(@tmp, "linked")
    git("init", "-q", @primary)
    git("-C", @primary, "commit", "-q", "--allow-empty", "-m", "init")
    git("-C", @primary, "worktree", "add", "-q", "--detach", @worktree)
    File.write(File.join(@primary, "devenv.local.nix"), PRIMARY_LOCAL_NIX)
  end

  teardown do
    FileUtils.rm_rf(@tmp)
  end

  test "primary_checkout resolves the primary checkout from a linked worktree" do
    assert_equal @primary, WorktreeSetup.primary_checkout(@worktree)
  end

  test "gives a worktree its own ports when it was created with another worktree's devenv.local.nix" do
    other = File.join(@tmp, "other")
    git("-C", @primary, "worktree", "add", "-q", "--detach", other)
    capture_io { WorktreeSetup.call(app_root: @primary, worktree_path: other) }
    dest = File.join(@worktree, "devenv.local.nix")
    FileUtils.cp(File.join(other, "devenv.local.nix"), dest)

    capture_io { WorktreeSetup.call(app_root: @primary, worktree_path: @worktree) }
    contents = File.read(dest)

    assert_includes File.read(File.join(other, "devenv.local.nix")), %(env.WEB_PORT = lib.mkForce "3010";)
    assert_equal 1, contents.scan(WorktreeSetup::BLOCK_START).size
    assert_includes contents, "worktree #2 (linked)"
    assert_includes contents, %(env.WEB_PORT = lib.mkForce "3020";)
    assert_equal 1, contents.scan('env.PARALLEL_WORKERS = "4";').size
  end

  test "rerunning setup leaves an already provisioned devenv.local.nix unchanged" do
    capture_io { WorktreeSetup.call(app_root: @primary, worktree_path: @worktree) }
    dest = File.join(@worktree, "devenv.local.nix")
    first = File.read(dest)

    capture_io { WorktreeSetup.call(app_root: @primary, worktree_path: @worktree) }

    assert_equal first, File.read(dest)
  end

  test "provisions shared services by default and isolated services with WORKTREE_ISOLATED_SERVICES=1" do
    dest = File.join(@worktree, "devenv.local.nix")

    capture_io { WorktreeSetup.call(app_root: @primary, worktree_path: @worktree) }
    shared = File.read(dest)

    assert_includes shared, "shared services for worktree #1 (linked)"
    assert_includes shared, "services.postgres.enable = lib.mkForce false;"
    assert_includes shared, %(env.DB_SUFFIX = lib.mkForce "_linked";)
    assert_not_includes shared, "services.postgres.port"

    with_isolated_services_env("1") do
      capture_io { WorktreeSetup.call(app_root: @primary, worktree_path: @worktree) }
    end
    isolated = File.read(dest)

    assert_equal 1, isolated.scan(WorktreeSetup::BLOCK_START).size
    assert_includes isolated, "isolated services for worktree #1 (linked)"
    assert_includes isolated, "services.postgres.port = lib.mkForce 5442;"
    assert_includes isolated, "services.sapporo.port = lib.mkForce 1132;"
    assert_not_includes isolated, "DB_SUFFIX = lib.mkForce"
    assert_not_includes isolated, "services.postgres.enable"

    capture_io { WorktreeSetup.call(app_root: @primary, worktree_path: @worktree) }

    assert_equal shared, File.read(dest)
  end

  test "remove keeps the worktree and says to start services when Postgres is unreachable" do
    capture_io { WorktreeSetup.call(app_root: @primary, worktree_path: @worktree) }
    dest = File.join(@worktree, "devenv.local.nix")
    File.write(dest, File.read(dest).sub(/env\.DB_PORT = lib\.mkForce "\d+";/, 'env.DB_PORT = lib.mkForce "1";'))

    error = assert_raises(WorktreeSetup::Error) do
      WorktreeSetup.remove(app_root: @primary, worktree_path: @worktree)
    end

    assert_includes error.message, "Could not reach Postgres on port 1"
    assert_includes error.message, "(cd #{@primary} && devenv up -d), then run this again"
    assert File.exist?(dest)
  end

  test "prune dry run lists removed worktrees' databases without dropping anything or pruning git" do
    capture_io { WorktreeSetup.call(app_root: @primary, worktree_path: @worktree) }
    gone = File.join(@tmp, "gone")
    git("-C", @primary, "worktree", "add", "-q", "--detach", gone)
    FileUtils.rm_rf(gone)
    WorktreeSetup.stubs(:database_names).with("5432").returns(
      %w[irida_next_test irida_next_test_3 irida_next_development_linked irida_next_test_gone_1 irida_next_production]
    )
    WorktreeSetup.expects(:drop_named_databases).never

    out, = capture_io { WorktreeSetup.prune(app_root: @primary) }

    assert_includes out, "  irida_next_test_gone_1\n"
    assert_not_includes out, "  irida_next_test\n"
    %w[irida_next_test_3 irida_next_development_linked irida_next_production].each do |name|
      assert_not_includes out, "  #{name}"
    end
    assert_includes WorktreeSetup.worktree_paths(@primary), gone
  end

  test "prune with drop runs git worktree prune and drops only orphans" do
    capture_io { WorktreeSetup.call(app_root: @primary, worktree_path: @worktree) }
    gone = File.join(@tmp, "gone")
    git("-C", @primary, "worktree", "add", "-q", "--detach", gone)
    FileUtils.rm_rf(gone)
    WorktreeSetup.stubs(:database_names).returns(%w[irida_next_test_3 irida_next_test_linked irida_next_test_gone])
    WorktreeSetup.expects(:drop_named_databases).with(%w[irida_next_test_gone], "5432")

    capture_io { WorktreeSetup.prune(app_root: @primary, drop: true) }

    assert_not_includes WorktreeSetup.worktree_paths(@primary), gone
  end

  test "prune says to start services when Postgres is unreachable, and only fails when dropping" do
    WorktreeSetup.stubs(:database_names).returns(nil)

    error = assert_raises(WorktreeSetup::Error) { capture_io { WorktreeSetup.prune(app_root: @primary, drop: true) } }
    assert_includes error.message, "(cd #{@primary} && devenv up -d), then run this again"

    _out, err = capture_io { WorktreeSetup.prune(app_root: @primary) }
    assert_includes err, "Could not reach Postgres on port 5432"

    assert_equal [ "", "" ], capture_io { WorktreeSetup.prune(app_root: @primary, quiet: true) }
  end

  private

  def with_isolated_services_env(value)
    original = ENV.fetch("WORKTREE_ISOLATED_SERVICES", nil)
    ENV["WORKTREE_ISOLATED_SERVICES"] = value
    yield
  ensure
    ENV["WORKTREE_ISOLATED_SERVICES"] = original
  end

  def git(*args)
    _out, err, status = Open3.capture3("git", "-c", "core.hooksPath=/dev/null", "-c", "user.name=test",
                                       "-c", "user.email=test@example.com", *args)
    assert status.success?, "git #{args.join(' ')} failed: #{err}"
  end
end

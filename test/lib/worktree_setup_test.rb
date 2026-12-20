# frozen_string_literal: true

require "test_helper"
require "open3"
require "tmpdir"
require Rails.root.join("bin/worktree_setup").to_s

class WorktreeSetupTest < ActiveSupport::TestCase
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

    assert_includes File.read(File.join(other, "devenv.local.nix")), "services.postgres.port = lib.mkForce 5442;"
    assert_equal 1, contents.scan(WorktreeSetup::OVERRIDE_MARKER).size
    assert_includes contents, "worktree #2 (linked)"
    assert_includes contents, "services.postgres.port = lib.mkForce 5452;"
    assert_equal 1, contents.scan('env.PARALLEL_WORKERS = "4";').size
  end

  test "rerunning setup leaves an already provisioned devenv.local.nix unchanged" do
    capture_io { WorktreeSetup.call(app_root: @primary, worktree_path: @worktree) }
    dest = File.join(@worktree, "devenv.local.nix")
    first = File.read(dest)

    capture_io { WorktreeSetup.call(app_root: @primary, worktree_path: @worktree) }

    assert_equal first, File.read(dest)
  end

  private

  def git(*args)
    _out, err, status = Open3.capture3("git", "-c", "core.hooksPath=/dev/null", "-c", "user.name=test",
                                       "-c", "user.email=test@example.com", *args)
    assert status.success?, "git #{args.join(' ')} failed: #{err}"
  end
end

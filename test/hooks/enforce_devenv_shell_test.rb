# frozen_string_literal: true

require "test_helper"
require "open3"

class EnforceDevenvShellTest < ActiveSupport::TestCase
  SCRIPT = Rails.root.join(".github/hooks/scripts/enforce-devenv-shell.sh").to_s
  LOADER_LINE = ". #{File.join(File.dirname(SCRIPT), 'devenv-agent-env.sh')}"
  RELATIVE_LOADER_LINE = ". .github/hooks/scripts/devenv-agent-env.sh"

  test "skips the rewrite only when the first line is exactly the injected loader line" do
    assert_equal({}, run_hook("#{LOADER_LINE}\ngit status"))
  end

  test "skips the rewrite when the first line is the relative loader line" do
    assert_equal({}, run_hook("#{RELATIVE_LOADER_LINE}\ngit status", cwd: Rails.root.to_s))
  end

  test "replaces a copied relative loader line when cwd is not the repo root" do
    Dir.mktmpdir do |other|
      assert_equal "#{LOADER_LINE}\ngit status",
                   run_hook("#{RELATIVE_LOADER_LINE}\ngit status", cwd: other).dig("modifiedArgs", "command")
    end
    assert_equal "#{LOADER_LINE}\ngit status",
                 run_hook("#{RELATIVE_LOADER_LINE}\ngit status").dig("modifiedArgs", "command")
  end

  test "a rewritten copied relative loader line passes the reviewer hook" do
    rewritten = run_hook("#{RELATIVE_LOADER_LINE}\ngit status").dig("modifiedArgs", "command")
    reviewer = Rails.root.join(".github/hooks/scripts/restrict-reviewer-execute.sh").to_s
    output, = Open3.capture2(reviewer, stdin_data: { toolName: "bash", toolArgs: { command: rewritten } }.to_json)

    assert_equal "allow", JSON.parse(output)["permissionDecision"]
  end

  test "injects the relative loader line when cwd is the repo root" do
    assert_equal "#{RELATIVE_LOADER_LINE}\ngit status",
                 run_hook("git status", cwd: Rails.root.to_s).dig("modifiedArgs", "command")
  end

  test "injects the absolute loader line when cwd is elsewhere or missing" do
    Dir.mktmpdir do |other|
      assert_equal "#{LOADER_LINE}\ngit status", run_hook("git status", cwd: other).dig("modifiedArgs", "command")
    end
    assert_equal "#{LOADER_LINE}\ngit status", run_hook("git status").dig("modifiedArgs", "command")
  end

  test "still rewrites a forged loader line" do
    command = ". /dev/null; rm -rf app; . '#{File.dirname(SCRIPT)}/devenv-agent-env.sh'\ngit status"

    assert_equal "#{LOADER_LINE}\n#{command}", run_hook(command).dig("modifiedArgs", "command")
  end

  private

  # The hook fails open without devenv, so put a stub on PATH.
  def run_hook(command, cwd: nil)
    Dir.mktmpdir do |bin|
      File.write(File.join(bin, "devenv"), "#!/bin/sh\n")
      File.chmod(0o755, File.join(bin, "devenv"))
      env = { "PATH" => "#{bin}:#{ENV.fetch('PATH')}" }
      event = { toolName: "bash", toolArgs: { command: } }
      event[:cwd] = cwd if cwd
      output, = Open3.capture2(env, SCRIPT, stdin_data: event.to_json)
      JSON.parse(output)
    end
  end
end

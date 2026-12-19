# frozen_string_literal: true

require "test_helper"
require "open3"

class EnforceDevenvShellTest < ActiveSupport::TestCase
  SCRIPT = Rails.root.join(".github/hooks/scripts/enforce-devenv-shell.sh").to_s
  LOADER_LINE = ". #{File.join(File.dirname(SCRIPT), 'devenv-agent-env.sh')}"

  test "skips the rewrite only when the first line is exactly the injected loader line" do
    assert_equal({}, run_hook("#{LOADER_LINE}\ngit status"))
  end

  test "still rewrites a forged loader line" do
    command = ". /dev/null; rm -rf app; . '#{File.dirname(SCRIPT)}/devenv-agent-env.sh'\ngit status"

    assert_equal "#{LOADER_LINE}\n#{command}", run_hook(command).dig("modifiedArgs", "command")
  end

  private

  # The hook fails open without devenv, so put a stub on PATH.
  def run_hook(command)
    Dir.mktmpdir do |bin|
      File.write(File.join(bin, "devenv"), "#!/bin/sh\n")
      File.chmod(0o755, File.join(bin, "devenv"))
      env = { "PATH" => "#{bin}:#{ENV.fetch('PATH')}" }
      output, = Open3.capture2(env, SCRIPT, stdin_data: { toolName: "bash", toolArgs: { command: } }.to_json)
      JSON.parse(output)
    end
  end
end

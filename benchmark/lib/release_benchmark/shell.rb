# frozen_string_literal: true

require "open3"
require "shellwords"

module ReleaseBenchmark
  class CommandError < StandardError
  end

  # Runs external commands, echoing them and failing loudly.
  module Shell
    module_function

    def run!(*cmd, env: {}, chdir: Dir.pwd, log: nil)
      puts "  $ #{cmd.shelljoin}" + (chdir == Dir.pwd ? "" : "  (in #{chdir})")
      options = { chdir: }
      if log
        options[:out] = [ log, "a" ]
        options[:err] = [ :child, :out ]
      end
      return true if system(env, *cmd, **options)

      raise CommandError, "Command failed (#{$?.exitstatus}): #{cmd.shelljoin}#{log ? " — see #{log}" : ''}"
    end

    def capture!(*cmd, env: {}, chdir: Dir.pwd)
      output, status = Open3.capture2e(env, *cmd, chdir:)
      raise CommandError, "Command failed (#{status.exitstatus}): #{cmd.shelljoin}\n#{output}" unless status.success?

      output
    end

    def timed
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      yield
      Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    end
  end
end

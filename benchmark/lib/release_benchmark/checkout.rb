# frozen_string_literal: true

require "fileutils"
require_relative "shell"
require_relative "overlay"

module ReleaseBenchmark
  # A prepared, detached git worktree of one release with gems, node packages and compiled assets.
  #
  # These are plain `git worktree add --detach` checkouts rather than `bin/worktree` ones: they never
  # use the development/test databases or devenv.local.nix, only the dedicated benchmark databases.
  class Checkout
    SECRET_KEY_BASE = "release-benchmark-#{'0' * 100}".freeze

    attr_reader :ref, :sha, :path, :root

    def self.resolve_sha(root, ref)
      Shell.capture!("git", "rev-parse", "--verify", "#{ref}^{commit}", chdir: root).strip
    end

    def initialize(root:, ref:)
      @root = root
      @ref = ref
      @sha = self.class.resolve_sha(root, ref)
      @path = File.join(root, "tmp/benchmarks/checkouts", sha[0, 12])
    end

    def short_sha
      sha[0, 8]
    end

    def prepare!(log:)
      unless File.directory?(path)
        FileUtils.mkdir_p(File.dirname(path))
        Shell.run!("git", "worktree", "add", "--detach", "--force", path, sha, chdir: root)
      end
      Overlay.apply!(root, path)
      warn_ruby_version
      return if File.exist?(setup_marker)

      puts "Preparing #{ref} (#{short_sha}) in #{path}; output in #{log}"
      Shell.run!("bundle", "install", "--quiet", env: base_env, chdir: path, log:)
      Shell.run!("pnpm", "install", "--frozen-lockfile", env: base_env, chdir: path, log:)
      rails!("assets:precompile", log:)
      File.write(setup_marker, sha)
    end

    def remove!
      Shell.run!("git", "worktree", "remove", "--force", path, chdir: root) if File.directory?(path)
    end

    def rails!(*args, env: {}, log: nil)
      Shell.run!("bin/rails", *args, env: rails_env.merge(env), chdir: path, log:)
    end

    def runner!(script, env: {}, log: nil)
      rails!("runner", script, env:, log:)
    end

    def base_env
      {
        "BUNDLE_GEMFILE" => File.join(path, "Gemfile"),
        "BUNDLE_BIN_PATH" => nil,
        "RUBYOPT" => nil,
        "RAILS_ENV" => nil
      }
    end

    def rails_env
      base_env.merge(
        "RAILS_ENV" => "benchmark",
        "SECRET_KEY_BASE" => SECRET_KEY_BASE,
        "DISABLE_DATABASE_ENVIRONMENT_CHECK" => "1",
        "RAILS_MAX_THREADS" => ENV.fetch("RAILS_MAX_THREADS", "5"),
        "WEB_CONCURRENCY" => ENV.fetch("WEB_CONCURRENCY", "2"),
        "BENCHMARK_REF" => ref,
        "BENCHMARK_SHA" => sha
      )
    end

    private

    def setup_marker
      File.join(path, "tmp/.benchmark-setup-done")
    end

    def warn_ruby_version
      version_file = File.join(path, ".ruby-version")
      return unless File.exist?(version_file)

      wanted = File.read(version_file).strip.delete_prefix("ruby-")
      return if wanted == RUBY_VERSION

      warn "WARNING: #{ref} wants Ruby #{wanted} but #{RUBY_VERSION} is active. If setup fails, benchmark each " \
           "release with `bin/benchmark run` under its own Ruby and combine them with `bin/benchmark report`."
    end
  end
end

# frozen_string_literal: true

require "fileutils"

# Provisions a linked git worktree with the gitignored, per-developer files
# devenv needs: `devenv.local.nix` port overrides, `config/master.key`, and
# `config/credentials.yml.enc`. `git worktree add` never brings these along
# on its own since they're gitignored (this app manages credentials and
# per-developer devenv overrides outside of git).
#
# Shared by `bin/worktree` (the explicit, documented entry point) and
# `.lefthook/post-checkout/worktree_setup.rb` (a `post-checkout` git hook
# safety net that catches worktrees created by other means, e.g. a bare
# `git worktree add` or an editor's built-in worktree creation) so both
# paths stay in sync.
#
# Keep this file compatible with macOS's system Ruby 2.6 (e.g. no
# `filter_map`): editors like VS Code run the post-checkout hook outside the
# devenv shell, where `ruby` resolves to /usr/bin/ruby.
module WorktreeSetup
  PORT_STEP = 10
  BASE_PORTS = {
    postgres: 5432,
    sapporo: 1122,
    vnu: 8888,
    rails: 3000
  }.freeze
  HEADER_PATTERN = /\A(.*?\}:)/m
  OVERRIDE_MARKER = "# --- bin/worktree: port overrides"
  OVERRIDE_END_MARKER = "# --- end bin/worktree overrides ---"
  # Matches a previously injected block, including the newline that
  # inject_overrides puts before it, so stripping it restores the original.
  OVERRIDE_BLOCK_PATTERN = /\n[ \t]*#{Regexp.escape(OVERRIDE_MARKER)}.*?#{Regexp.escape(OVERRIDE_END_MARKER)}[ \t]*\n/m
  DEFAULT_LOCAL_NIX = <<~NIX
    { pkgs, lib, ... }:

    {
    }
  NIX

  # app_root is the primary checkout's working directory; worktree_path is
  # the linked worktree to provision (already created by the time this
  # runs, so it's listed by `git worktree list`).
  def self.call(app_root:, worktree_path:)
    worktree_path = File.realpath(worktree_path)
    index = worktree_index(app_root, worktree_path)

    if index.nil?
      warn "#{worktree_path} is not a known git worktree of #{app_root}; skipping."
      return
    end

    write_devenv_overrides(app_root, worktree_path, index) unless index.zero?
    copy_gitignored_file(app_root, worktree_path, "config/master.key")
    copy_gitignored_file(app_root, worktree_path, "config/credentials.yml.enc")
  end

  # The primary checkout (listed first by `git worktree list`) is index 0
  # and keeps the default ports. A linked worktree keeps the index already
  # recorded in its own devenv.local.nix unless another worktree claims it
  # (e.g. a block copied over from the worktree it was created from);
  # otherwise it gets the lowest index no other worktree claims. A position
  # in `git worktree list` isn't usable here: it shifts as worktrees are
  # added and removed, which handed the same ports to two worktrees.
  def self.worktree_index(app_root, worktree_path)
    output = IO.popen(%w[git worktree list --porcelain], chdir: app_root, &:read)
    paths = output.lines.grep(/^worktree /).map { |line| line.sub("worktree ", "").strip }
    return unless paths.include?(worktree_path)
    return 0 if paths.first == worktree_path

    claimed = (paths - [ worktree_path ]).map { |path| claimed_index(path) }.compact
    current = claimed_index(worktree_path)
    return current if current && !claimed.include?(current)

    (1..).find { |index| !claimed.include?(index) }
  end

  def self.claimed_index(path)
    local_nix = File.join(path, "devenv.local.nix")
    return unless File.exist?(local_nix)

    File.read(local_nix)[/#{Regexp.escape(OVERRIDE_MARKER)} for worktree #(\d+)/, 1]&.to_i
  end

  # The primary checkout, resolved from any working tree of the repository
  # (including a linked worktree), via the shared `.git` directory.
  def self.primary_checkout(dir)
    common_dir = IO.popen(%w[git rev-parse --path-format=absolute --git-common-dir], chdir: dir, &:read).strip
    File.dirname(common_dir)
  end

  # Always (re)writes this worktree's port block. A devenv.local.nix that is
  # already in the new worktree (e.g. copied over by an editor from the
  # worktree it was created from) may carry *that* worktree's ports, so an
  # existing block is replaced rather than trusted.
  def self.write_devenv_overrides(app_root, worktree_path, index)
    dest = File.join(worktree_path, "devenv.local.nix")

    offset = index * PORT_STEP
    ports = BASE_PORTS.transform_values { |port| port + offset }

    override_block = <<~NIX
      #{OVERRIDE_MARKER} for worktree ##{index} (#{File.basename(worktree_path)}) ---
      # devenv.nix derives DB_PORT, GA4GH_WES_URL, and VALIDATOR_PORT from these, so overriding
      # just the allocated ports here is enough to keep everything in sync.
      services.postgres.port = lib.mkForce #{ports[:postgres]};
      processes.sapporo.ports.http.allocate = lib.mkForce #{ports[:sapporo]};
      processes.vnu.ports.http.allocate = lib.mkForce #{ports[:vnu]};
      env.WEB_PORT = lib.mkForce "#{ports[:rails]}";
      #{OVERRIDE_END_MARKER}
    NIX

    source_local_nix = [ dest, File.join(app_root, "devenv.local.nix") ].find { |path| File.exist?(path) }
    base_contents = source_local_nix ? File.read(source_local_nix) : DEFAULT_LOCAL_NIX
    replaced = base_contents.match?(OVERRIDE_BLOCK_PATTERN)
    base_contents = base_contents.gsub(OVERRIDE_BLOCK_PATTERN, "")
    File.write(dest, inject_overrides(base_contents, override_block))
    action = replaced ? "Replaced existing bin/worktree overrides in" : "Wrote"
    puts "#{action} #{dest} (Postgres=#{ports[:postgres]}, Sapporo=#{ports[:sapporo]}, vnu=#{ports[:vnu]}, Rails=#{ports[:rails]})"
  end

  def self.inject_overrides(contents, override_block)
    match = HEADER_PATTERN.match(contents)
    raise "devenv.local.nix must start with a Nix function header ending in '}:'" unless match

    header = ensure_lib_arg(match[1])
    body = contents[match[1].length..]
    brace_index = body.index("{")
    raise "Could not find the opening '{' of the devenv.local.nix attribute set" unless brace_index

    insertion_point = brace_index + 1
    "#{header}#{body[0...insertion_point]}\n#{override_block}#{body[insertion_point..]}"
  end

  # `lib` needs to be a bound argument of the devenv.local.nix function for
  # `lib.mkForce` to be usable in the body we inject above.
  def self.ensure_lib_arg(header)
    return header if header.include?("lib")

    header.sub(/\{\s*/, "{ lib, ")
  end

  def self.copy_gitignored_file(app_root, worktree_path, relative_path)
    source = File.join(app_root, relative_path)
    dest = File.join(worktree_path, relative_path)

    unless File.exist?(source)
      warn "#{relative_path} not found in #{app_root}; copy it manually before running bin/setup in the new worktree."
      return
    end

    if File.exist?(dest)
      puts "#{dest} already exists; leaving it alone."
      return
    end

    FileUtils.mkdir_p(File.dirname(dest))
    FileUtils.cp(source, dest)
    puts "Copied #{relative_path}"
  end
end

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
module WorktreeSetup
  PORT_STEP = 10
  BASE_PORTS = {
    postgres: 5432,
    sapporo: 1122,
    rails: 3000
  }.freeze
  HEADER_PATTERN = /\A(.*?\}:)/m
  OVERRIDE_MARKER = "# --- bin/worktree: port overrides"
  DEFAULT_LOCAL_NIX = <<~NIX
    { pkgs, lib, ... }:

    {
    }
  NIX

  # app_root is the primary checkout's working directory; worktree_path is
  # the linked worktree to provision (already created by the time this
  # runs, so its index is its position in `git worktree list`).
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

  # `git worktree list --porcelain` lists the main checkout first, followed
  # by every linked worktree in creation order; a worktree's position in
  # that list is a stable, collision-free index to base port offsets on.
  def self.worktree_index(app_root, worktree_path)
    output = IO.popen(%w[git worktree list --porcelain], chdir: app_root, &:read)
    paths = output.lines.grep(/^worktree /).map { |line| line.sub("worktree ", "").strip }
    paths.index(worktree_path)
  end

  def self.write_devenv_overrides(app_root, worktree_path, index)
    dest = File.join(worktree_path, "devenv.local.nix")
    if File.exist?(dest) && File.read(dest).include?(OVERRIDE_MARKER)
      puts "#{dest} already has bin/worktree overrides; leaving it alone."
      return
    end

    offset = index * PORT_STEP
    ports = BASE_PORTS.transform_values { |port| port + offset }

    override_block = <<~NIX
      #{OVERRIDE_MARKER} for worktree ##{index} (#{File.basename(worktree_path)}) ---
      # devenv.nix derives DB_PORT and GA4GH_WES_URL from these, so overriding
      # just the allocated ports here is enough to keep everything in sync.
      services.postgres.port = lib.mkForce #{ports[:postgres]};
      processes.sapporo.ports.http.allocate = lib.mkForce #{ports[:sapporo]};
      env.WEB_PORT = lib.mkForce "#{ports[:rails]}";
      # --- end bin/worktree overrides ---
    NIX

    source_local_nix = File.join(app_root, "devenv.local.nix")
    base_contents = File.exist?(source_local_nix) ? File.read(source_local_nix) : DEFAULT_LOCAL_NIX
    File.write(dest, inject_overrides(base_contents, override_block))
    puts "Wrote #{dest} (Postgres=#{ports[:postgres]}, Sapporo=#{ports[:sapporo]}, Rails=#{ports[:rails]})"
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

# frozen_string_literal: true

require "digest"
require "fileutils"

# Provisions a linked git worktree with the gitignored, per-developer files
# devenv needs: `devenv.local.nix` overrides, `config/master.key`, and
# `config/credentials.yml.enc`. `git worktree add` never brings these along
# on its own since they're gitignored (this app manages credentials and
# per-developer devenv overrides outside of git).
#
# By default a linked worktree shares the main checkout's Postgres,
# Sapporo/WES, and vnu (so only the main checkout runs `devenv up`) and keeps
# its data apart via a per-worktree DB_SUFFIX on its database names. With
# WORKTREE_ISOLATED_SERVICES=1 (`bin/worktree --isolated-services`) it gets
# its own Postgres/Sapporo/vnu on offset ports instead, for branches that
# change their versions or Postgres's initialScript.
#
# Shared databases of worktrees removed without `bin/worktree remove` (e.g.
# by VS Code) are found and dropped afterwards by `prune`, since nothing
# hooks worktree removal.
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
  class Error < StandardError; end

  PORT_STEP = 10
  DEFAULT_PORTS = {
    postgres: 5432,
    sapporo: 1122,
    vnu: 8888,
    rails: 3000
  }.freeze
  # Port overrides the main checkout's own devenv.local.nix may set (including
  # the older `processes.<name>.ports.http.allocate` form for Sapporo and vnu).
  PORT_PATTERNS = {
    postgres: /^\s*services\.postgres\.port\s*=\s*(?:lib\.mkForce\s+)?(\d+)\s*;/,
    sapporo: /^\s*(?:services\.sapporo\.port|processes\.sapporo\.ports\.http\.allocate)\s*=\s*(?:lib\.mkForce\s+)?(\d+)\s*;/,
    vnu: /^\s*(?:services\.vnu\.port|processes\.vnu\.ports\.http\.allocate)\s*=\s*(?:lib\.mkForce\s+)?(\d+)\s*;/,
    rails: /^\s*env\.WEB_PORT\s*=\s*(?:lib\.mkForce\s+)?"(\d+)"\s*;/
  }.freeze
  # The longest dev/test database name plus Rails' parallel-test "_NN"
  # suffix must fit Postgres's 63-byte identifier limit.
  MAX_DB_SUFFIX_LENGTH = 63 - "irida_next_cable_development".length - "_NN".length
  DATABASE_NAME_PATTERN = /\Airida_next_(?:jobs_|cable_)?(?:development|test)/
  # A dev/test database with a worktree suffix: "_" and a letter right after
  # the base name (db_suffix guarantees it), so the main checkout's
  # unsuffixed databases and their parallel-test copies ("_<digit>...") and
  # production databases never match.
  ORPHAN_DATABASE_PATTERN = /#{DATABASE_NAME_PATTERN.source}_[a-z][a-z0-9_]*\z/
  BLOCK_START = "# --- bin/worktree:"
  BLOCK_END = "# --- end bin/worktree overrides ---"
  BLOCK_PATTERN = /^#{Regexp.escape(BLOCK_START)}.*?^#{Regexp.escape(BLOCK_END)}\n/m
  HEADER_PATTERN = /\A(.*?\}:)/m
  DEFAULT_LOCAL_NIX = <<~NIX
    { pkgs, lib, ... }:

    {
    }
  NIX

  # app_root is the primary checkout's working directory (see
  # primary_checkout), whose devenv.local.nix, ports, and credentials
  # worktrees are based on; worktree_path is the linked worktree to
  # provision (already created by the time this runs, so it's listed by
  # `git worktree list`).
  def self.call(app_root:, worktree_path:, isolated: ENV["WORKTREE_ISOLATED_SERVICES"] == "1")
    worktree_path = File.realpath(worktree_path)
    index = worktree_index(app_root, worktree_path)

    if index.nil?
      warn "#{worktree_path} is not a known git worktree of #{app_root}; skipping."
      return
    end

    write_devenv_overrides(app_root, worktree_path, index, isolated: isolated) unless index.zero?
    copy_gitignored_file(app_root, worktree_path, "config/master.key")
    copy_gitignored_file(app_root, worktree_path, "config/credentials.yml.enc")
  end

  # Removes a linked worktree, then drops its suffixed databases from the
  # shared Postgres (isolated worktrees' databases live in their own
  # .devenv/state, which `git worktree remove` deletes along with them).
  def self.remove(app_root:, worktree_path:, force: false)
    worktree_path = File.realpath(worktree_path)
    paths = worktree_paths(app_root)
    raise "#{worktree_path} is not a linked git worktree of #{app_root}" unless paths.index(worktree_path)&.positive?

    contents = read_local_nix(worktree_path)
    suffix = local_db_suffix(contents)
    port = contents[/^env\.DB_PORT = lib\.mkForce "(\d+)";/, 1] || DEFAULT_PORTS[:postgres].to_s
    other_suffixes = (paths - [ worktree_path ]).map { |path| local_db_suffix(read_local_nix(path)) }.compact
    drop = suffix && !other_suffixes.include?(suffix)

    # Checked before removing the worktree: afterwards its devenv.local.nix
    # (and so its DB_SUFFIX) is gone and re-running can't find the databases.
    if drop
      names = database_names(port)
      if names.nil?
        raise Error, "Could not reach Postgres on port #{port}, so #{worktree_path} was not removed.\n" \
                     "Start services in the main checkout: (cd #{paths.first} && devenv up -d), then run this again."
      end
    end

    system("git", "worktree", "remove", *("--force" if force), worktree_path, chdir: app_root, exception: true)
    puts "Removed worktree #{worktree_path}"

    if suffix.nil?
      puts "No DB_SUFFIX in its devenv.local.nix; no shared databases to drop."
    elsif !drop
      warn "Another worktree also uses DB_SUFFIX #{suffix}; leaving its databases alone."
    else
      drop_databases(names, suffix, port, other_suffixes)
    end
  end

  # Finds (and with drop: true, drops) shared-Postgres databases left behind
  # by linked worktrees removed without `bin/worktree remove` (VS Code's
  # worktree cleanup, archiving an Agents session, a bare `git worktree
  # remove`, `rm -rf`, ...): nothing hooks those removals, and afterwards the
  # worktree's devenv.local.nix (and so its DB_SUFFIX) is gone. Anything not
  # covered by a live worktree's suffix is an orphan.
  #
  # Without drop: true it has no side effects (not even `git worktree
  # prune`): stale worktree entries are treated as gone instead. quiet: true
  # (for the post-checkout hook) prints only when orphans exist.
  def self.prune(app_root:, drop: false, quiet: false)
    system("git", "worktree", "prune", chdir: app_root, exception: true) if drop

    port = main_ports(read_local_nix(app_root))[:postgres].to_s
    names = database_names(port)
    if names.nil?
      return if quiet

      message = "Could not reach Postgres on port #{port}, so no worktree databases were checked.\n" \
                "Start services in the main checkout: (cd #{app_root} && devenv up -d), then run this again."
      raise Error, message if drop

      warn message
      return
    end

    orphans = orphan_databases(names, live_db_suffixes(app_root))
    if orphans.empty?
      puts "No orphaned worktree databases on port #{port}." unless quiet
    elsif drop
      drop_named_databases(orphans, port)
    else
      puts "Orphaned worktree databases on port #{port} (no live worktree uses their DB_SUFFIX):"
      orphans.each { |name| puts "  #{name}" }
      puts "Drop them with: (cd #{app_root} && bin/worktree prune --yes)"
    end
  end

  # Suffixed dev/test databases that no live suffix accounts for, with or
  # without a parallel-test "_N". A name that could belong to a live
  # worktree (e.g. "_feat" + parallel "_2" vs. a removed "feat-2"'s
  # "_feat_2") is kept: when ambiguous, err on the side of not dropping.
  def self.orphan_databases(names, live_suffixes)
    live = live_suffixes.map { |suffix| /#{DATABASE_NAME_PATTERN.source}#{Regexp.escape(suffix)}(?:_\d+)?\z/ }
    names.grep(ORPHAN_DATABASE_PATTERN).reject { |name| live.any? { |pattern| name.match?(pattern) } }
  end

  # Every suffix a live linked worktree uses or would get: the DB_SUFFIX in
  # its devenv.local.nix, plus the one derived from its name in case that
  # file hasn't been provisioned (yet).
  def self.live_db_suffixes(app_root)
    live_worktree_paths(app_root).drop(1).flat_map do |path|
      [ local_db_suffix(read_local_nix(path)), db_suffix(File.basename(path)) ]
    end.compact.uniq
  end

  # Like worktree_paths, minus entries git reports as prunable (their
  # directory is gone and they aren't locked).
  def self.live_worktree_paths(app_root)
    output = IO.popen(%w[git worktree list --porcelain], chdir: app_root, &:read)
    output.split(/\n{2,}/).reject { |entry| entry.match?(/^prunable\b/) }.map { |entry| entry[/^worktree (.+)$/, 1] }.compact
  end

  def self.local_db_suffix(contents)
    contents[/^env\.DB_SUFFIX = lib\.mkForce "(_[a-z0-9_]+)";/, 1]
  end

  # The primary checkout (listed first by `git worktree list`) is index 0
  # and keeps the default ports. A linked worktree keeps the index already
  # recorded in its own devenv.local.nix unless another worktree claims it
  # (e.g. a block copied over from the worktree it was created from);
  # otherwise it gets the lowest index no other worktree claims. A position
  # in `git worktree list` isn't usable here: it shifts as worktrees are
  # added and removed, which handed the same ports to two worktrees.
  def self.worktree_index(app_root, worktree_path)
    paths = worktree_paths(app_root)
    return unless paths.include?(worktree_path)
    return 0 if paths.first == worktree_path

    claimed = (paths - [ worktree_path ]).map { |path| claimed_index(path) }.compact
    current = claimed_index(worktree_path)
    return current if current && !claimed.include?(current)

    (1..).find { |index| !claimed.include?(index) }
  end

  # Matches both the shared/isolated block headers and the older
  # "port overrides" one.
  def self.claimed_index(path)
    local_nix = File.join(path, "devenv.local.nix")
    return unless File.exist?(local_nix)

    File.read(local_nix)[/^#{Regexp.escape(BLOCK_START)} .* for worktree #(\d+) /, 1]&.to_i
  end

  # The primary checkout, resolved from any working tree of the repository
  # (including a linked worktree), via the shared `.git` directory. Expanded
  # in Ruby rather than with `--path-format=absolute`, which needs git 2.31+.
  def self.primary_checkout(dir)
    common_dir = IO.popen(%w[git rev-parse --git-common-dir], chdir: dir, &:read).strip
    File.dirname(File.expand_path(common_dir, dir))
  end

  def self.worktree_paths(app_root)
    output = IO.popen(%w[git worktree list --porcelain], chdir: app_root, &:read)
    output.lines.grep(/^worktree /).map { |line| line.sub("worktree ", "").strip }
  end

  def self.write_devenv_overrides(app_root, worktree_path, index, isolated:)
    dest = File.join(worktree_path, "devenv.local.nix")
    main_contents = read_local_nix(app_root)
    base_contents = File.exist?(dest) ? File.read(dest) : main_contents
    block = override_block(index: index, name: File.basename(worktree_path), main_ports: main_ports(main_contents),
                           isolated: isolated)
    contents = apply_overrides(base_contents, block)

    if contents == base_contents && File.exist?(dest)
      puts "#{dest} already has these bin/worktree overrides; leaving it alone."
    else
      File.write(dest, contents)
      puts "Wrote #{dest} (#{isolated ? 'isolated' : 'shared'} services)"
    end
  end

  def self.read_local_nix(dir)
    path = File.join(dir, "devenv.local.nix")
    File.exist?(path) ? File.read(path) : DEFAULT_LOCAL_NIX
  end

  # The main checkout's ports: its devenv.local.nix overrides if any, else
  # devenv.nix's defaults.
  def self.main_ports(local_nix_contents)
    contents = local_nix_contents.sub(BLOCK_PATTERN, "")
    DEFAULT_PORTS.to_h { |service, port| [ service, contents[PORT_PATTERNS[service], 1]&.to_i || port ] }
  end

  # "_<worktree name>", restricted to [a-z0-9_] and truncated with a short
  # hash when needed to keep every database name within Postgres's limit.
  # Always starts with "_" and a letter (digit-led names get a "wt_"
  # prefix): Rails' parallel test databases append "_<digit>" to the main
  # checkout's unsuffixed names, so a worktree named "3" would otherwise own
  # irida_next_test_3, the main checkout's 4th parallel test database, and
  # `prune` couldn't tell the two apart (see ORPHAN_DATABASE_PATTERN).
  def self.db_suffix(name)
    slug = name.downcase.gsub(/[^a-z0-9_]+/, "_").gsub(/\A_+|_+\z/, "")
    slug = "worktree" if slug.empty?
    slug = "wt_#{slug}" if slug.match?(/\A\d/)
    suffix = "_#{slug}"
    return suffix if suffix.length <= MAX_DB_SUFFIX_LENGTH

    hash = Digest::SHA256.hexdigest(name)[0, 8]
    "#{suffix[0, MAX_DB_SUFFIX_LENGTH - hash.length - 1].sub(/_+\z/, '')}_#{hash}"
  end

  def self.override_block(index:, name:, main_ports:, isolated:)
    offset = index * PORT_STEP
    web_port = main_ports[:rails] + offset

    if isolated
      <<~NIX
        #{BLOCK_START} isolated services for worktree ##{index} (#{name}) ---
        # Runs its own Postgres, Sapporo/WES, and vnu (`devenv up -d` here) on
        # offset ports; devenv.nix derives DB_PORT, GA4GH_WES_URL, and
        # VALIDATOR_PORT from them.
        services.postgres.port = lib.mkForce #{main_ports[:postgres] + offset};
        services.sapporo.port = lib.mkForce #{main_ports[:sapporo] + offset};
        services.vnu.port = lib.mkForce #{main_ports[:vnu] + offset};
        env.WEB_PORT = lib.mkForce "#{web_port}";
        #{BLOCK_END}
      NIX
    else
      <<~NIX
        #{BLOCK_START} shared services for worktree ##{index} (#{name}) ---
        # Uses the main checkout's Postgres, Sapporo/WES, and vnu (start them
        # there with `devenv up -d`); this worktree's data lives in databases
        # suffixed with DB_SUFFIX. Use `bin/worktree --isolated-services <path>`
        # for dedicated services instead.
        services.postgres.enable = lib.mkForce false;
        services.vnu.enable = lib.mkForce false;
        services.sapporo.enable = lib.mkForce false;
        env.DB_PORT = lib.mkForce "#{main_ports[:postgres]}";
        env.GA4GH_WES_URL = lib.mkForce "http://localhost:#{main_ports[:sapporo]}";
        env.VALIDATOR_PORT = lib.mkForce "#{main_ports[:vnu]}";
        env.DB_SUFFIX = lib.mkForce "#{db_suffix(name)}";
        env.WEB_PORT = lib.mkForce "#{web_port}";
        #{BLOCK_END}
      NIX
    end
  end

  # Replaces an existing bin/worktree block in place (including the older
  # per-worktree "port overrides" block), or injects a new one.
  def self.apply_overrides(contents, block)
    return contents.sub(BLOCK_PATTERN) { block } if contents.match?(BLOCK_PATTERN)

    inject_overrides(contents, block)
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

  # Only names that are one of this app's dev/test databases with exactly
  # this suffix (optionally a parallel-test "_N"), so the main checkout's
  # unsuffixed databases can never match. Names that also fit another live
  # worktree's suffix are skipped, since e.g. "_feat" + parallel "_2" is
  # indistinguishable from worktree "feat-2"'s "_feat_2".
  def self.database_names_for_suffix(names, suffix, other_suffixes = [])
    raise ArgumentError, "suffix must start with '_'" unless suffix.to_s.start_with?("_")

    pattern = ->(s) { /#{DATABASE_NAME_PATTERN.source}#{Regexp.escape(s)}(?:_\d+)?\z/ }
    names.grep(pattern.call(suffix)).reject { |name| other_suffixes.any? { |other| name.match?(pattern.call(other)) } }
  end

  def self.psql_env
    { "PGPASSWORD" => ENV.fetch("DB_PASSWORD", "test"), "PGCONNECT_TIMEOUT" => "5" }
  end

  def self.psql_command(port)
    [ "psql", "-h", ENV.fetch("DB_HOST", "localhost"), "-p", port, "-U", ENV.fetch("DB_USERNAME", "test"),
      "-d", "postgres", "-Atq", "-v", "ON_ERROR_STOP=1" ]
  end

  # Every database name on the Postgres at port, or nil if it's unreachable.
  def self.database_names(port)
    output = IO.popen(psql_env, [ *psql_command(port), "-c", "SELECT datname FROM pg_database" ], err: File::NULL, &:read)
    output.lines.map(&:strip) if Process.last_status.success?
  rescue SystemCallError
    nil
  end

  def self.drop_databases(names, suffix, port, other_suffixes)
    dropped = database_names_for_suffix(names, suffix, other_suffixes)
    puts "No databases ending in #{suffix} found." if dropped.empty?
    drop_named_databases(dropped, port)
  end

  def self.drop_named_databases(names, port)
    names.each do |name|
      system(psql_env, *psql_command(port), "-c", %(DROP DATABASE IF EXISTS "#{name}" WITH (FORCE)), exception: true)
      puts "Dropped database #{name}"
    end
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

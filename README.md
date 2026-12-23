# IRIDA Next

> IRIDA Next is an open source bioinformatics platform for the storage, management, and analysis of genomic sequences and metadata.

## Contributing

[`devenv`](https://devenv.sh/) provides the reproducible development environment for this project. Follow the [devenv getting started instructions](https://devenv.sh/getting-started/) to install Nix and devenv. Nix must have flakes and the new CLI enabled. Add the following to `~/.config/nix/nix.conf`:

```ini
experimental-features = nix-command flakes
```

To load the environment automatically, [install direnv](https://devenv.sh/automatic-shell-activation/) and allow the project:

```bash
direnv allow .
```

Once direnv is allowed, it automatically activates devenv when you enter the repository.

### Setup and start the application

Run the idempotent setup script from inside devenv. It installs Ruby and JavaScript dependencies, installs the git hooks, syncs icons, builds JavaScript, and prepares the database:

```bash
bin/setup --skip-server
```

Start the devenv-managed services in one terminal:

```bash
devenv up
```

Then start Rails, CSS, JavaScript, and GoodJob in another terminal:

```bash
devenv processes start app
```

Stop them again with `devenv processes stop app` (the devenv services keep running).

Navigate in your browser to [http://localhost:3000](http://localhost:3000). To run setup and start the application directly, omit `--skip-server` from `bin/setup`.

The following commands are useful when diagnosing or managing the development services:

```bash
devenv processes status
devenv processes logs <process-name>
devenv processes restart <process-name>
```

### Working from multiple git worktrees

`devenv.local.nix` (per-developer overrides), `config/master.key`, and `config/credentials.yml.enc` are all gitignored, so a plain `git worktree add` won't bring them into a new worktree. Use `bin/worktree` instead:

```bash
bin/worktree ../irida-next-feature-x feature-x
cd ../irida-next-feature-x
direnv allow .
bin/setup --skip-server
```

This copies the gitignored configuration and credentials into the new worktree. By default, the new worktree uses the main checkout's PostgreSQL, Sapporo/WES, and vnu HTML validator rather than starting its own, so keep them running in the main checkout (`devenv up -d` there). Its data stays separate in databases named with a per-worktree `DB_SUFFIX`, and it gets its own Rails port. Use `bin/worktree --isolated-services <path> [<branch>]` for a worktree that needs its own PostgreSQL, Sapporo/WES, and vnu on separate ports, for example when a branch changes their versions.

To remove a worktree and drop its databases, run `bin/worktree remove <path>`. For worktrees removed some other way (for example by VS Code), run `bin/worktree prune` to list their leftover databases and `bin/worktree prune --yes` to drop them. To move an existing worktree to shared services, run `bin/worktree <path>` for it, then `bin/rails db:prepare` inside it.

The `post-checkout` hook installed by `bin/setup` automatically performs the same provisioning when a worktree is created with another tool, such as a plain `git worktree add` or an editor. The hook is idempotent, so it is safe to use `bin/worktree` even if it has already run.

### Devenv task shortcuts

Run tasks with `devenv tasks run <task>`. Tasks wait for required services and some skip work when their inputs have not changed:

- `repo:preflight` checks that Rails, PostgreSQL, Sapporo/WES, vnu, and pnpm are ready.
- `rails:db:prepare` prepares the database only when migrations, schema, or seeds changed.
- `rails:db:test:reset` recreates the test database and reloads the schema.
- `rails:test:targeted` runs Rails tests when application or test inputs changed.
- `repo:lint` runs the repository's formatting and linting suite.
- `ci:fast` runs RuboCop and the Rails unit/integration tests.

### Testing

```bash
bin/rails test
bin/rails test:system
```

To run system tests with a visible browser:

```bash
HEADLESS=false bin/rails test:system
```

JavaScript tests can be run with:

```bash
pnpm test:js
pnpm test:js:coverage
```

Playwright and its browser are provided by devenv; do not install browser binaries separately.

### Formatting and linting

Lefthook installs pre-commit hooks automatically during setup. The hooks format and lint staged Ruby, JavaScript, TypeScript, CSS, JSON, Markdown, YAML, and ERB files, and normalize locale files.

To run the complete suite manually:

```bash
devenv tasks run repo:lint
```

To bypass the hooks for a commit (not recommended):

```bash
git commit --no-verify
```

View test coverage by opening `coverage/index.html`.

## Documentation

See [docs](https://phac-nml.github.io/irida-next/).

## Repository subagents

Specialized subagents are configured in [`.github/agents/`](.github/agents/) for feature planning, implementation, research, issue writing, code review, and security review. See the [subagent guide](docs/development/subagents.md) for their purposes and when to use each one.

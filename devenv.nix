{ pkgs, lib, config, inputs, ... }:

lib.mkMerge [
  {
    # Derived (not hardcoded) from the sapporo process's allocated port so that
    # overriding `processes.sapporo.ports.http.allocate` (e.g. per git worktree,
    # in devenv.local.nix) is enough to keep this URL in sync.
    env.GA4GH_WES_URL = lib.mkDefault "http://localhost:${toString config.processes.sapporo.ports.http.value}";
    # Read by config/database.yml so overriding `services.postgres.port`
    # (e.g. per git worktree) is enough to point Rails at the right Postgres.
    env.DB_PORT = lib.mkDefault (toString config.services.postgres.port);
    env.PLAYWRIGHT_BROWSERS_PATH="${pkgs.playwright.passthru.browsers}";
    env.PLAYWRIGHT_SKIP_VALIDATE_HOST_REQUIREMENTS="true";

    # https://devenv.sh/packages/
    packages = with pkgs; [
      pkg-config
      libyaml.dev
      openssl.dev
      coreutils
      curl
      postgresql_18
      nodejs_24
      jq
      file
      yq
      playwright-test
      gh
      ffmpeg-headless # ffmpeg/ffprobe, e.g. for verifying recorded .webm walkthroughs
    ];

    # https://devenv.sh/languages/
    languages.ruby = {
      enable = true;
      versionFile = ./.ruby-version;
      bundler.enable = false; # don't install bundler package from nix as this is already included with ruby
    };

    languages.javascript = {
      enable = true;
      # Pin Corepack to Node 24 so pnpm/yarn shims run on Node 24
      package = pkgs.nodejs_24;
      corepack.enable = true;
    };

    # https://devenv.sh/processes/
    # processes.dev.exec = "${lib.getExe pkgs.watchexec} -n -- ls -la";

    # https://devenv.sh/services/
    services.postgres = {
      enable = true;
      package = pkgs.postgresql_18;
      createDatabase = false;
      port = 5432;
      initialScript = ''
        CREATE ROLE test LOGIN SUPERUSER PASSWORD 'test';
        CREATE EXTENSION IF NOT EXISTS hstore;
        CREATE EXTENSION IF NOT EXISTS pg_trgm;
      '';
      listen_addresses = "localhost";
    };

    # https://devenv.sh/scripts/
    scripts.install-ruby-lsp = {
      exec = ''
        newestAvailableRubyLspVersion="$(gem search ruby-lsp -r | grep 'ruby-lsp ' | awk '{print $2}' | tr -d '()')";
        newestInstalledRubyLspVersion="$(gem list ruby-lsp | grep 'ruby-lsp ' | awk '{print $2}' | tr -d '(),')";

        if [ "$newestInstalledRubyLspVersion" != "$newestAvailableRubyLspVersion" ]; then
          echo "❌ ruby-lsp version installed does not match newest available version of $newestAvailableRubyLspVersion."
          gem install ruby-lsp
        else
          echo "✅ ruby-lsp version installed matches newest available version."
        fi

        echo
      '';
      description = "Install ruby-lsp gem";
    };

    scripts.validate-playwright = {
      exec = ''
        playwrightNpmVersion="$(pnpm list playwright --lockfile-only | grep playwright | awk -F'@' '{print $2}')"

        echo "❄️ Playwright nix version: ${pkgs.playwright-test.version}"
        echo "📦 Playwright npm version: $playwrightNpmVersion"

        if [ "${pkgs.playwright-test.version}" != "$playwrightNpmVersion" ]; then
            echo "❌ Playwright versions in nix (in devenv.yaml) and npm (in package.json) are not the same! Please adapt the configuration."
        else
            echo "✅ Playwright versions in nix and npm are the same"
        fi

        echo
        env | grep ^PLAYWRIGHT
      '';
      description = "Validate playwright";
    };

    # https://devenv.sh/basics/
    enterShell = ''
      install-ruby-lsp
      validate-playwright
    '';

    # https://devenv.sh/tasks/
    tasks = {
      # Runs db:prepare (migrate/load schema) once Postgres is ready, but
      # only when migrations/schema/seeds actually changed since the last
      # successful run, so rails:up doesn't pay this cost on every restart.
      "rails:db:prepare" = {
        exec = "bin/rails db:prepare";
        after = [ "devenv:processes:postgres@ready" ];
        execIfModified = [
          "db/migrate/**"
          "db/structure.sql"
          "db/seeds.rb"
        ];
      };

      # Ensures the DB is migrated and Sapporo/WES is ready before handing
      # off to bin/dev (foreman), without taking over bin/dev's own
      # lifecycle: Postgres/Sapporo stay independently managed via
      # `devenv up`/`devenv processes *`, so restarting bin/dev never
      # restarts them.
      "rails:up" = {
        exec = "bin/dev";
        after = [
          "rails:db:prepare"
          "devenv:processes:sapporo@ready"
        ];
      };

      # Fast "is the environment actually usable" check, with no side
      # effects, so an agent can confirm Postgres/Sapporo/Rails/pnpm are
      # all healthy before making changes instead of guessing from errors.
      "repo:preflight" = {
        exec = ''
          set -e
          bin/rails runner 'puts "rails: ok"'
          pnpm -v > /dev/null && echo "pnpm: ok"
          echo "environment ready"
        '';
        after = [
          "devenv:processes:postgres@ready"
          "devenv:processes:sapporo@ready"
        ];
      };

      # The full lint/format suite from lefthook.yml and AGENTS.md's
      # "Linting & Formatting" section, as one command. Prettier is scoped
      # to files changed versus HEAD (mirroring lefthook's staged-files
      # behavior) since reformatting the whole repo would produce unrelated
      # diff noise; everything else is safe to run repo-wide.
      "repo:lint" = {
        exec = ''
          set -e
          bundle exec rubocop -A
          bundle exec herb format
          bundle exec herb lint
          pnpm eslint --fix
          files=$(git diff --name-only --diff-filter=ACMR -- '*.js' '*.jsx' '*.ts' '*.tsx' '*.css' '*.json' '*.md')
          if [ -n "$files" ]; then
            pnpm exec prettier --write $files
          fi

          yaml_files=$(git diff --name-only --diff-filter=ACMR -- '*.yml' '*.yaml' \
            | grep -Ev '(^|/)(\.herb\.yml|\.octocov\.yml|\.rubocop\.yml|lefthook\.yml|pnpm-lock\.yaml|pnpm-workspace\.yaml)$|^config/i18n-tasks\.yml$|^config/locales/|^\.github/workflows/|^test/fixtures/' \
            || true)
          if [ -n "$yaml_files" ]; then
            yq -i -S '.' -Y $yaml_files
          fi

          bundle exec i18n-tasks normalize
        '';
      };

      # bin/rails test, skipped when nothing under app/test/db/migrate/config
      # has changed since the last successful run.
      "rails:test:targeted" = {
        exec = "bin/rails test";
        after = [ "devenv:processes:postgres@ready" ];
        execIfModified = [
          "app/**"
          "test/**"
          "db/migrate/**"
          "config/**"
          "Gemfile.lock"
        ];
      };

      # Readiness-gated test DB reset: drops and recreates the test
      # database, then reloads the schema (db:test:purge + load_schema).
      # Wipes all data unconditionally; does not run db:seed, since
      # Minitest tests load their own data via test/fixtures per run.
      "rails:db:test:reset" = {
        exec = "bin/rails db:test:prepare";
        after = [ "devenv:processes:postgres@ready" ];
      };

      # Reduced, fast local CI subset (style + unit/integration tests only)
      # for iterative feedback during agent-driven work; see bin/ci for the
      # full parity suite (adds system tests, Brakeman, bundler-audit, and
      # the seed replant check).
      "ci:fast" = {
        exec = ''
          set -e
          bin/rubocop
          bin/rails test
        '';
        after = [ "devenv:processes:postgres@ready" ];
      };
    };

    # https://devenv.sh/tests/
    enterTest = ''
      echo "Running tests"
      git --version | grep --color=auto "${pkgs.git.version}"
    '';

    # See full reference at https://devenv.sh/reference/options/
  }
  (lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    enterShell = ''
      # add libnss_sss.so.2 to LD_PRELOAD if it exists, to avoid issues with SSSD and NSS
      LIBNSS_SSS_PATH=$(find /lib /usr/lib /lib64 /usr/lib64 -name "libnss_sss.so.2" 2>/dev/null | head -n 1)
      if [ -n "$LIBNSS_SSS_PATH" ]; then
        export LD_PRELOAD="$LIBNSS_SSS_PATH"
      fi
    '';
  })
]

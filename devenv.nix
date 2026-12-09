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
      # Ensures Postgres and Sapporo/WES are up and passing their readiness
      # probes before handing off to bin/dev (foreman), without taking over
      # bin/dev's own lifecycle: Postgres/Sapporo stay independently managed
      # via `devenv up`/`devenv processes *`, so restarting bin/dev never
      # restarts them.
      "rails:up" = {
        exec = "bin/dev";
        after = [
          "devenv:processes:postgres@ready"
          "devenv:processes:sapporo@ready"
        ];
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

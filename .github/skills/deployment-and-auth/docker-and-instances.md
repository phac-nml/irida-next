# Docker containers and multiple instances

Part of the [deployment-and-auth skill](SKILL.md).

## Docker containers

- `bin/docker-entrypoint`: if the command ends in `./bin/rails server`, it runs `./bin/rails db:prepare` (creates and seeds a missing database, otherwise runs pending migrations), then `exec`s the command. Other commands, such as a job worker, skip it.
- Containers may be scaled out, and web and job workers may run as separate containers. The container filesystem is temporary and not shared.
- **Mounted config:** deployments typically mount, rather than build in:
  - `config/credentials.yml.enc` (gitignored, so never in a clean checkout);
  - the master key (excluded by `.dockerignore`; supplied as `RAILS_MASTER_KEY` or a mounted key file);
  - `config/authentication/auth_config.yml` and `config/pipelines/pipelines.json`, replacing the committed copies.
- Read config through `Rails.application.credentials`, `ENV.fetch` with a safe default, or the existing loaders, and cope with missing credentials keys (follow the `credentials.x.nil?` / `dig` guards in `production.rb`'s `action_mailer` block and `application.rb`'s `ga4gh_wes` block). Never assume a file's contents came from the repo.
- Never put secrets, keys or deployment-specific config in the image, the `Dockerfile` or the repo. Check `.dockerignore` when adding a secret-bearing file. Note that `credentials.yml.enc` is gitignored but not dockerignored.
- A new config file a deployment may override needs a committed default (or must be optional) and documentation saying it's mountable. Changing the format or schema of `auth_config.yml` or `pipelines.json` is deployment-facing: keep it backward compatible or fail with a clear error, and call it out in the PR description.
- New settings: `ENV.fetch("NAME", default)` or credentials; document env vars in `docs-site/docs/configuration/options.md`.

## Multiple instances and separate workers

- Use Active Storage APIs (`blob.open`, `download`, service/signed URLs), never local file paths. Never pass files between web and jobs through local disk.
- No instance-local shared state. Production sets no `config.cache_store`, so Rails falls back to an instance-local store: don't use `Rails.cache` for anything that must be shared. Action Cable uses `solid_cable` (database-backed) in production, so broadcasts reach all instances. Any request may hit any instance.
- Jobs: GoodJob. Don't rely on async or in-web execution (production doesn't set an execution mode; dev runs workers separately via `Procfile.dev`'s `GOOD_JOB_EXECUTION_MODE=external`). Cron jobs (`config/initializers/good_job.rb`, toggled by `ENABLE_CRON`, default `true`) run in the worker process. Jobs that call blob storage include `RetriesTransientBlobErrors`.
- Migrations run at container start, possibly on several instances at once. Rails' default migration advisory lock makes a concurrent run fail with `ActiveRecord::ConcurrentMigrationError` instead of migrating twice. Migrations must be safe while old code is still serving: additive first, destructive in a later release, and no long locks on big tables.

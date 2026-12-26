---
name: deployment-and-auth
description: Deployment-neutral rules for IRIDA Next code that touches Active Storage, attachments, uploads/downloads, data exports, authentication, users, OmniAuth/Devise providers, Docker/entrypoints, environment variables, credentials or mounted config files (auth_config.yml, pipelines.json), production config, caching, Action Cable/Turbo broadcasts, background jobs, or migrations.
tools: rg, glob, view
---

# Deployment & Authentication (IRIDA Next)

IRIDA Next is open source and deployed as Docker containers built from the repo's `Dockerfile`. Installs differ, so code must work for all of them.

## Deployment neutrality

- **Auth:** any mix of local Devise accounts, SAML, Entra ID or the developer provider (OmniAuth). **Storage:** any Active Storage service in `config/storage.yml` (Disk, S3, GCS, Azure Blob), chosen by `RAILS_STORAGE_SERVICE`.
- Keep every path; no feature may require one. For example, nothing may work only with password sign-in. Profile fields such as `first_name`/`last_name` can come from an identity provider and are overwritten at each sign-in.

## Must-follow rules

- Use Active Storage APIs, never local file paths; the container filesystem is temporary and not shared.
- No instance-local state that must be shared (including `Rails.cache`); any request may hit any instance.
- Jobs may run in a separate container or host; never pass files between web and jobs through local disk.
- Migrations run at container start, possibly on several instances at once, and must be safe while old code is still serving.
- Config comes from `ENV.fetch` with safe defaults or `Rails.application.credentials`, guarded for missing keys; deployments may mount their own `auth_config.yml` and `pipelines.json`.
- Never put secrets, keys or deployment-specific config in the image, the `Dockerfile` or the repo.

## Reference files

- [omniauth.md](omniauth.md) — read when touching sign-in, users created from provider data, `auth_config.yml`, adding an OmniAuth provider, the local password toggle, or OmniAuth tests.
- [docker-and-instances.md](docker-and-instances.md) — read when touching the entrypoint or `db:prepare`, mounted config and credentials, new env vars, caching, Action Cable, GoodJob jobs or cron, blob-storage retries, or migrations.

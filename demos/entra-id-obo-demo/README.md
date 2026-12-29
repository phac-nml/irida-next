# Entra ID On-Behalf-Of (OBO) demo

Demonstrates how a trusted integration — like **BDIP**, which creates Samples and uploads Files to
IRIDA Next on behalf of signed-in users — can authenticate to IRIDA Next's GraphQL API using the
_user's own_ Entra ID identity instead of a shared service-account Personal Access Token (PAT).

The integration's confidential middle-tier API performs Entra ID's
[**On-Behalf-Of (OBO)**](https://learn.microsoft.com/en-us/entra/identity-platform/v2-oauth2-on-behalf-of-flow)
flow: it exchanges the signed-in user's own access token for a new one scoped to IRIDA Next,
without ever seeing the user's password or holding an IRIDA Next credential. IRIDA Next then
validates that token's audience/issuer/tenant/scope and maps it back to the same linked user
account (see [`app/services/entra_id/access_token_validator.rb`](/app/services/entra_id/access_token_validator.rb)
and [docs-site/docs/extend/graphql.md](/docs-site/docs/extend/graphql.md)), so operations are
attributed to the real user, not to a shared BDIP account.

## Why entra-local's `main` branch isn't enough

[`entra-local`](https://github.com/cmaneu/entra-local) is a local, MSAL-compatible emulator of
Entra ID, useful for running this demo without a real Azure tenant. Its `main` branch does **not**
support the OBO flow. This demo instead builds entra-local from
[PR #27](https://github.com/cmaneu/entra-local/pull/27) — a draft, unmerged branch
(`copilot/research-missing-product-feature`) that adds it.

> [!WARNING]
> That branch is an **unmerged draft** of a third-party project: it can be force-pushed, changed,
> or closed at any time. The steps below pin a known-good commit
> (`ed7c9bf00f23fa59b58a7158f0dae383e7271382`, 2026-07-13) for reproducibility. If PR #27 merges,
> switch to `main` once it includes OBO support; otherwise re-verify against the latest commit on
> that branch before relying on it again.

## Prerequisites

Run every command in this README from the **IRIDA Next repository root**, through
`devenv shell --`, so the Node, pnpm and Ruby used are devenv's.

1. IRIDA Next's development environment is set up, including its database:
   `devenv shell -- bin/setup --skip-server`.
2. IRIDA Next's background services (Postgres and Sapporo) are running, e.g. via `devenv up` in
   a separate terminal. Don't start IRIDA Next itself yet — step 2 starts it with the extra
   certificate configuration this demo needs.
3. You know the URL IRIDA Next will be served on. This README uses `http://localhost:3000` (the
   default); a git worktree created with `bin/worktree` uses a different port (its `WEB_PORT` in
   `devenv.local.nix`), so substitute your own URL wherever `http://localhost:3000` appears below.

## 1. Build and run entra-local

entra-local needs Node ≥ 22.13 and pnpm 11, which devenv provides. It pins a slightly different
pnpm version in its `packageManager` field, so its `pnpm` commands set
`pnpm_config_pm_on_fail=ignore` to use devenv's pnpm instead of failing with "This project is
configured to use 11.5.2 of pnpm".

```sh
devenv shell -- git clone https://github.com/cmaneu/entra-local.git /tmp/entra-local
devenv shell -- git -C /tmp/entra-local checkout ed7c9bf00f23fa59b58a7158f0dae383e7271382
pnpm_config_pm_on_fail=ignore devenv shell -- pnpm -C /tmp/entra-local install
pnpm_config_pm_on_fail=ignore devenv shell -- pnpm -C /tmp/entra-local run build

# ORIGIN_MODE=compat collapses login/portal/graph onto a single https://localhost:8443 origin,
# so no /etc/hosts changes are needed. TENANT_ID is fixed so it matches this README's examples.
pnpm_config_pm_on_fail=ignore ORIGIN_MODE=compat TENANT_ID=11111111-1111-1111-1111-111111111111 \
  devenv shell -- pnpm -C /tmp/entra-local start
```

Leave this running. entra-local serves a self-signed certificate (written to
`/tmp/entra-local/data/tls/cert.pem` on first start), which three clients need to trust:

- **Node** (`register-irida-next-app.mjs` and `server.mjs`), to call entra-local's admin API and
  token endpoint. Node ignores the system trust store and uses its own bundled CAs, so pass
  `NODE_EXTRA_CA_CERTS=/tmp/entra-local/data/tls/cert.pem` (shown in steps 2 and 4).
- **IRIDA Next (Ruby)**, so `AccessTokenValidator` can fetch entra-local's JWKS to verify bearer
  tokens. Without this, every bearer-token request falls back to anonymous and logs
  `Faraday::SSLError ... certificate verify failed (self-signed certificate)`.
- **Your browser**, for the sign-in pages. Accept the certificate warning once by visiting
  https://localhost:8443 and choosing to proceed.

None of these require `sudo`. For IRIDA Next, build a CA bundle that contains devenv's normal CA
bundle plus entra-local's certificate (the normal CAs are kept so IRIDA Next's other outbound
HTTPS calls still work):

```sh
devenv shell -- bash -c 'cat "$NIX_SSL_CERT_FILE" /tmp/entra-local/data/tls/cert.pem > /tmp/entra-local/ca-bundle.pem'
```

IRIDA Next is pointed at this bundle via `NIX_SSL_CERT_FILE` when you start it in step 2.

> [!IMPORTANT]
> Use `NIX_SSL_CERT_FILE`, not `SSL_CERT_FILE`. devenv's Ruby is linked against Nix's OpenSSL,
> which reads `NIX_SSL_CERT_FILE` and ignores `SSL_CERT_FILE`, so `SSL_CERT_FILE` has no effect
> here. The bundle must also contain the normal CAs, not just entra-local's certificate, because it
> replaces the default trust store instead of adding to it.

entra-local also has a `node dist/index.js trust --apply` command, but on Linux it installs the
certificate system-wide with `sudo update-ca-certificates`, and isn't needed with the approach
above.

## 2. Register IRIDA Next as a downstream resource app

Against the running entra-local instance:

```sh
NODE_EXTRA_CA_CERTS=/tmp/entra-local/data/tls/cert.pem \
  devenv shell -- node demos/entra-id-obo-demo/register-irida-next-app.mjs http://localhost:3000   # IRIDA Next's base URL
```

This uses entra-local's (intentionally unauthenticated, local-dev-only) admin REST API to register
an "IRIDA Next" app with the `access_as_user` and `api` delegated scopes that
`AccessTokenValidator`/`GraphqlPolicy` require (the former to accept the token at all, the latter
to allow mutations), plus an extra redirect URI on entra-local's seeded "Sample OBO SPA" app so
`server.mjs` (step 4) can use it, and prints:

- A `client_id` / `client_secret` pair and ready-to-paste `entra_id:` credentials block.
- A reminder of the `IRIDA_NEXT_APP_ID` to pass to `server.mjs` in step 4.

Paste the printed credentials block into IRIDA Next's encrypted credentials
(`devenv shell -- bin/rails credentials:edit`), and add `entra_id` to the `omniauth_providers` list
in `config/authentication/auth_config.yml`. The `base_url` credential key (added alongside this
demo) is what points both interactive sign-in and bearer-token validation at entra-local instead of
production Microsoft endpoints.

Then start IRIDA Next with **`NIX_SSL_CERT_FILE`** set to the bundle from step 1. If it's already
running, stop it first: the credentials and `auth_config.yml` are only read at boot, and a server
started without `NIX_SSL_CERT_FILE` can't verify entra-local's certificate.

```sh
NIX_SSL_CERT_FILE=/tmp/entra-local/ca-bundle.pem devenv shell -- bin/dev
```

## 3. Link the demo user's account (one-time, manual)

Bearer-token authentication requires an IRIDA Next `User` already linked to the Entra identity
(see `user_from_entra_id_claims` in
[`app/controllers/concerns/sessionless_authentication.rb`](/app/controllers/concerns/sessionless_authentication.rb)).
There's no way to create that link other than a real interactive sign-in, so do this once:

1. Visit IRIDA Next and sign in via the Entra ID provider.
2. Choose `alice@entralocal.dev` if entra-local shows its account picker (one of entra-local's
   seeded demo users — the picker is passwordless, so there's nothing to type). entra-local may
   instead sign you straight back in to IRIDA Next without showing the picker; step 4's
   `currentUser` query confirms which account was linked.

## 4. Run the demo

```sh
NODE_EXTRA_CA_CERTS=/tmp/entra-local/data/tls/cert.pem \
IRIDA_NEXT_APP_ID=<client_id from step 2> \
IRIDA_NEXT_URL=http://localhost:3000 \
  devenv shell -- node demos/entra-id-obo-demo/server.mjs
```

Then open **http://localhost:5174** in a browser:

1. Click **Sign in with Entra ID**. This redirects your browser to entra-local for a real
   authorization-code + PKCE sign-in (simulating a user signing in to "BDIP's" frontend), and
   always shows entra-local's account picker — even if you've already signed in before in this
   session — so you can switch accounts (or re-confirm the same one) each time.
2. Pick `alice@entralocal.dev` from the account picker.
3. The app's confidential middle-tier backend then, server-side:
   - **Performs the OBO exchange**: exchanges Alice's token for one scoped to IRIDA Next (with both
     the `access_as_user` and `api` scopes), using one of entra-local's seeded sample apps as
     "BDIP's confidential middle-tier API".
   - **Calls IRIDA Next's GraphQL API** (`{ currentUser { id email } }`) using that token as a
     bearer token, and renders the response on the page — attributed to Alice, not a shared BDIP
     service account.
4. If `currentUser` resolved (i.e. Alice is linked), a **Create project** form appears. Enter a
   project name and submit it to issue the `createProject` mutation as Alice — with no `groupId`
   given it's created in her own namespace, and with no `path` given IRIDA Next auto-generates one
   from the name, exactly like creating a project from IRIDA Next's own UI. This shows that
   mutations, not just queries, are correctly attributed to the real user (and gated by the `api`
   scope, matching Personal Access Token behavior).

Click **Start over** to return to the sign-in page and try again (e.g. as `bob@entralocal.dev`,
whose IRIDA Next account isn't linked, to see `currentUser` come back `null` and the "Create
project" form not appear).

## Files

| File                                                           | Purpose                                                                                             |
| -------------------------------------------------------------- | --------------------------------------------------------------------------------------------------- |
| [`register-irida-next-app.mjs`](./register-irida-next-app.mjs) | One-time setup: registers IRIDA Next as a resource app + scopes in entra-local.                     |
| [`server.mjs`](./server.mjs)                                   | The demo web app: authorization-code sign-in → OBO exchange → GraphQL query/mutation, in a browser. |

Both scripts use only Node's built-in `http`/`crypto`/`fetch` — no dependencies to install.

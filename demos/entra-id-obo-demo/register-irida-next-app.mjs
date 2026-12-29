#!/usr/bin/env node
// Registers "IRIDA Next" as a downstream resource application in entra-local, using its
// unauthenticated admin REST API, and exposes the `access_as_user` and `api` delegated scopes
// that AccessTokenValidator/GraphqlPolicy require (see
// app/services/entra_id/access_token_validator.rb and app/policies/graphql_policy.rb) — the
// former to be accepted at all, the latter to be allowed to perform mutations. Also registers
// this demo's own web app (server.mjs) as an additional redirect URI on entra-local's seeded
// "Sample OBO SPA" app, since server.mjs reuses that seeded app as "BDIP's frontend".
//
// Usage:
//   node register-irida-next-app.mjs [irida-next-base-url]
//
// Env vars:
//   ENTRA_LOCAL_URL   Base URL of the running entra-local instance (default https://localhost:8443)
//   PORT              Port server.mjs will listen on (default 5174); only used to register the
//                      matching redirect URI here.

const entraLocalUrl = process.env.ENTRA_LOCAL_URL ?? "https://localhost:8443";
const iridaNextBaseUrl = process.argv[2] ?? "http://localhost:3000";
const demoAppPort = process.env.PORT ?? "5174";

// entra-local's seeded "Sample OBO SPA" app (see its src/store/seed.ts) that server.mjs reuses to
// stand in for "BDIP's frontend".
const BDIP_SPA_APP_ID = "cccccccc-0000-0000-0000-000000000008";

async function adminApi(path, body, method = "POST") {
  const response = await fetch(`${entraLocalUrl}/admin/api${path}`, {
    method,
    headers: { "content-type": "application/json" },
    body: JSON.stringify(body),
  });

  const payload = await response.json();
  if (!response.ok) {
    throw new Error(
      `${path} failed (${response.status}): ${JSON.stringify(payload)}`,
    );
  }
  return payload;
}

async function registerDemoAppRedirectUri() {
  try {
    await adminApi(`/apps/${BDIP_SPA_APP_ID}/redirectUris`, {
      uri: `http://localhost:${demoAppPort}/callback`,
      type: "spa",
    });
  } catch (error) {
    // Already registered from a previous run — fine, nothing else returns a 409 here.
    if (!error.message.includes("409")) throw error;
  }
}

async function main() {
  console.log(
    `Registering "IRIDA Next" with entra-local at ${entraLocalUrl}...`,
  );

  await registerDemoAppRedirectUri();

  const app = await adminApi("/apps", {
    displayName: "IRIDA Next",
    isConfidential: true,
    redirectUris: [
      { uri: `${iridaNextBaseUrl}/users/auth/entra_id/callback`, type: "web" },
    ],
  });

  // AccessTokenValidator (app/services/entra_id/access_token_validator.rb) accepts `api://<client_id>`
  // as the audience by default, and entra-local's OBO exchange resolves the downstream resource by
  // looking up the exact `appIdUri` a requested scope is prefixed with — so appIdUri must be set to
  // `api://<this app's own client_id>` (it can't be known until after creation) rather than an
  // arbitrary custom identifier.
  //
  // User.from_omniauth (app/models/user.rb) requires first_name/last_name, which Devise's
  // omniauth-entra-id strategy maps from the given_name/family_name ID token claims. entra-local
  // only emits these when the client app explicitly requests them as optional claims, and silently
  // ignores optionalClaims on app creation, so they're set here instead.
  await adminApi(
    `/apps/${app.id}`,
    {
      appIdUri: `api://${app.id}`,
      optionalClaims: {
        idToken: [
          { name: "given_name", essential: false },
          { name: "family_name", essential: false },
        ],
      },
    },
    "PATCH",
  );

  await adminApi(`/apps/${app.id}/scopes`, {
    value: "access_as_user",
    adminConsentDisplayName: "Access IRIDA Next as the signed-in user",
    isEnabled: true,
  });

  // Needed for GraphqlPolicy#mutate? to allow this token to perform mutations (not just queries),
  // exactly like a Personal Access Token with the `api` scope — see
  // docs-site/docs/extend/graphql.md's "Token Scopes" section.
  await adminApi(`/apps/${app.id}/scopes`, {
    value: "api",
    adminConsentDisplayName: "Read and write access to the IRIDA Next API",
    isEnabled: true,
  });

  const secret = await adminApi(`/apps/${app.id}/secrets`, {
    displayName: "entra-id-obo-demo",
  });

  console.log("\nDone! IRIDA Next app registered:");
  console.log(`  client_id (appId): ${app.id}`);
  console.log(`  client_secret:     ${secret.secretText}`);
  console.log(
    "\nPaste the following into config/credentials.yml.enc (bin/rails credentials:edit):",
  );
  console.log(`
entra_id:
  client_id: ${app.id}
  client_secret: ${secret.secretText}
  tenant_id: ${process.env.TENANT_ID ?? "11111111-1111-1111-1111-111111111111"}
  base_url: ${entraLocalUrl}
`);
  console.log(
    'And add "entra_id" to the omniauth_providers list in config/authentication/auth_config.yml.\n',
  );
  console.log(
    `Downstream resource scopes exposed for the OBO exchange: api://${app.id}/access_as_user and api://${app.id}/api\n` +
      `(pass this app's appId as IRIDA_NEXT_APP_ID when running server.mjs)`,
  );
}

main().catch((error) => {
  console.error(error.message);
  process.exitCode = 1;
});

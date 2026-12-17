#!/usr/bin/env node
// Registers "IRIDA Next" as a downstream resource application in entra-local, using its
// unauthenticated admin REST API, and exposes the `access_as_user` delegated scope that
// AccessTokenValidator requires (see app/services/entra_id/access_token_validator.rb).
//
// Usage:
//   node register-irida-next-app.mjs [irida-next-base-url]
//
// Env vars:
//   ENTRA_LOCAL_URL   Base URL of the running entra-local instance (default https://localhost:8443)

const entraLocalUrl = process.env.ENTRA_LOCAL_URL ?? "https://localhost:8443";
const iridaNextBaseUrl = process.argv[2] ?? "http://localhost:3000";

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

async function main() {
  console.log(
    `Registering "IRIDA Next" with entra-local at ${entraLocalUrl}...`,
  );

  const app = await adminApi("/apps", {
    displayName: "IRIDA Next",
    isConfidential: true,
    redirectUris: [
      { uri: `${iridaNextBaseUrl}/users/auth/entra_id/callback`, type: "web" },
    ],
    // User.from_omniauth (app/models/user.rb) requires first_name/last_name, which Devise's
    // omniauth-entra-id strategy maps from the given_name/family_name ID token claims. entra-local
    // only emits these when the client app explicitly requests them as optional claims.
    optionalClaims: {
      idToken: [
        { name: "given_name", essential: false },
        { name: "family_name", essential: false },
      ],
    },
  });

  // AccessTokenValidator (app/services/entra_id/access_token_validator.rb) accepts `api://<client_id>`
  // as the audience by default, and entra-local's OBO exchange resolves the downstream resource by
  // looking up the exact `appIdUri` a requested scope is prefixed with — so appIdUri must be set to
  // `api://<this app's own client_id>` (it can't be known until after creation) rather than an
  // arbitrary custom identifier.
  await adminApi(`/apps/${app.id}`, { appIdUri: `api://${app.id}` }, "PATCH");

  await adminApi(`/apps/${app.id}/scopes`, {
    value: "access_as_user",
    adminConsentDisplayName: "Access IRIDA Next as the signed-in user",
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
    `Downstream resource scope exposed for the OBO exchange: api://${app.id}/access_as_user\n` +
      `(pass this app's appId as IRIDA_NEXT_APP_ID when running bdip-integration-demo.mjs)`,
  );
}

main().catch((error) => {
  console.error(error.message);
  process.exitCode = 1;
});

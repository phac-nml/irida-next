#!/usr/bin/env node
// Simulates BDIP: a trusted integration that signs a user in via Entra ID's Device Code flow,
// exchanges that user's token for one scoped to IRIDA Next via the On-Behalf-Of (OBO) flow, and
// calls IRIDA Next's GraphQL API as that user — instead of a separate "BDIP" service account.
//
// This mirrors the real flow documented in docs-site/docs/extend/graphql.md: BDIP's confidential
// middle-tier API performs the OBO exchange; IRIDA Next's AccessTokenValidator (see
// app/services/entra_id/access_token_validator.rb) validates the resulting bearer token's
// audience/issuer/tenant/scope and maps it back to the signed-in IRIDA Next user.
//
// Prerequisites (see README.md): entra-local running with OBO support, IRIDA Next registered via
// register-irida-next-app.mjs, and the demo user (alice@entralocal.dev) already signed in to
// IRIDA Next at least once via the entra_id provider so her account is linked.
//
// Env vars:
//   ENTRA_LOCAL_URL      Base URL of the running entra-local instance (default https://localhost:8443)
//   TENANT_ID            Must match entra-local's configured tenant (default 11111111-...-111111111111)
//   IRIDA_NEXT_APP_ID    The IRIDA Next client_id printed by register-irida-next-app.mjs (required)
//   IRIDA_NEXT_URL       Base URL of the running IRIDA Next instance (default http://localhost:3000)

const entraLocalUrl = process.env.ENTRA_LOCAL_URL ?? "https://localhost:8443";
const tenantId =
  process.env.TENANT_ID ?? "11111111-1111-1111-1111-111111111111";
const iridaNextAppId = process.env.IRIDA_NEXT_APP_ID;
const iridaNextUrl = process.env.IRIDA_NEXT_URL ?? "http://localhost:3000";

// entra-local seeds a fixed "three-tier" OBO sample pair (see its src/store/seed.ts). Reusing them
// here stands in for "BDIP's SPA" and "BDIP's confidential middle-tier API" so this demo doesn't
// need to register any new BDIP-side apps.
const BDIP_SPA_APP_ID = "cccccccc-0000-0000-0000-000000000008";
const BDIP_MIDDLE_TIER_APP_ID = "cccccccc-0000-0000-0000-000000000009";
const BDIP_MIDDLE_TIER_SECRET = "obo-middle-tier-secret";

if (!iridaNextAppId) {
  console.error(
    "Missing IRIDA_NEXT_APP_ID. Run register-irida-next-app.mjs first, then:",
  );
  console.error(
    "  IRIDA_NEXT_APP_ID=<client_id> node bdip-integration-demo.mjs",
  );
  process.exit(1);
}

const tokenEndpoint = `${entraLocalUrl}/${tenantId}/oauth2/v2.0/token`;
const deviceCodeEndpoint = `${entraLocalUrl}/${tenantId}/oauth2/v2.0/devicecode`;

async function postForm(url, params) {
  const response = await fetch(url, {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams(params),
  });
  const payload = await response.json();
  if (!response.ok) {
    throw new Error(
      `POST ${url} failed (${response.status}): ${JSON.stringify(payload)}`,
    );
  }
  return payload;
}

// Step 1: sign a user in to "BDIP's" SPA via Device Code flow, scoped to the middle-tier API.
// This stands in for the browser-based sign-in BDIP's own frontend would normally perform.
async function signInAsUser() {
  const authorization = await postForm(deviceCodeEndpoint, {
    client_id: BDIP_SPA_APP_ID,
    scope: `api://${BDIP_MIDDLE_TIER_APP_ID}/access_as_user`,
  });

  console.log(
    "\n--- Step 1: sign in as the user (simulating BDIP's frontend) ---",
  );
  console.log(authorization.message);
  console.log(`Or open: ${authorization.verification_uri_complete}`);
  console.log(
    "Pick alice@entralocal.dev from the account picker and approve the request.\n",
  );

  const intervalMs = (authorization.interval ?? 5) * 1000;
  const deadline = Date.now() + authorization.expires_in * 1000;

  while (Date.now() < deadline) {
    await new Promise((resolve) => setTimeout(resolve, intervalMs));
    const response = await fetch(tokenEndpoint, {
      method: "POST",
      headers: { "content-type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        grant_type: "urn:ietf:params:oauth:grant-type:device_code",
        client_id: BDIP_SPA_APP_ID,
        device_code: authorization.device_code,
      }),
    });
    const payload = await response.json();
    if (response.ok) return payload.access_token;
    if (payload.error !== "authorization_pending") {
      throw new Error(`Device code polling failed: ${JSON.stringify(payload)}`);
    }
  }
  throw new Error("Timed out waiting for the user to approve the device code.");
}

// Step 2: BDIP's confidential middle-tier API exchanges the user's token for one scoped to IRIDA
// Next, without ever seeing the user's password or IRIDA Next credentials.
async function exchangeOnBehalfOf(userAccessToken) {
  console.log(
    "--- Step 2: exchange the user's token for one scoped to IRIDA Next (OBO) ---",
  );
  const result = await postForm(tokenEndpoint, {
    grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
    requested_token_use: "on_behalf_of",
    assertion: userAccessToken,
    client_id: BDIP_MIDDLE_TIER_APP_ID,
    client_secret: BDIP_MIDDLE_TIER_SECRET,
    scope: `api://${iridaNextAppId}/access_as_user`,
  });
  console.log(
    `Received an IRIDA Next-scoped token (scope: ${result.scope}).\n`,
  );
  return result.access_token;
}

// Step 3: call IRIDA Next's GraphQL API as the user, using the OBO token as a bearer token.
async function callIridaNextGraphql(iridaNextAccessToken) {
  console.log(
    "--- Step 3: call IRIDA Next's GraphQL API as the signed-in user ---",
  );
  const response = await fetch(`${iridaNextUrl}/api/graphql`, {
    method: "POST",
    headers: {
      "content-type": "application/json",
      authorization: `Bearer ${iridaNextAccessToken}`,
    },
    body: JSON.stringify({ query: "{ currentUser { id email } }" }),
  });
  const payload = await response.json();
  console.log(`IRIDA Next responded (HTTP ${response.status}):`);
  console.log(JSON.stringify(payload, null, 2));
}

async function main() {
  const userAccessToken = await signInAsUser();
  const iridaNextAccessToken = await exchangeOnBehalfOf(userAccessToken);
  await callIridaNextGraphql(iridaNextAccessToken);
}

main().catch((error) => {
  console.error(error.message);
  process.exitCode = 1;
});

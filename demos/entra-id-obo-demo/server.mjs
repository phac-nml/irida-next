#!/usr/bin/env node
// A tiny "BDIP" demo web app: a confidential middle-tier backend that signs a user in via a real
// browser redirect to Entra ID, exchanges their token for one scoped to IRIDA Next via the
// On-Behalf-Of (OBO) flow, and calls IRIDA Next's GraphQL API as that user — instead of a shared
// BDIP service account. Open http://localhost:5174 and click through it like a real user would.
//
// Once signed in, the success page also offers a "Create project" form that issues the
// `createProject` mutation (under the signed-in user's own namespace, auto-generating the path
// from the name exactly like IRIDA Next's own UI does), to demonstrate that mutations — not just
// queries — are correctly attributed to the real user and gated by the `api` scope.
//
// This mirrors the real flow documented in docs-site/docs/extend/graphql.md: BDIP's confidential
// middle-tier API performs the OBO exchange, requesting both the required `access_as_user` scope
// and the `api` scope (needed for mutations — see GraphqlPolicy#mutate?); IRIDA Next's
// AccessTokenValidator (see app/services/entra_id/access_token_validator.rb) validates the
// resulting bearer token's audience/issuer/tenant/scope and maps it back to the signed-in IRIDA
// Next user.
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
//   PORT                 Port this demo app listens on (default 5174, which entra-local's seeded
//                        "Sample OBO SPA" app already trusts as a redirect URI — no extra setup)

import { createServer } from "node:http";
import { randomBytes, createHash } from "node:crypto";

const entraLocalUrl = process.env.ENTRA_LOCAL_URL ?? "https://localhost:8443";
const tenantId =
  process.env.TENANT_ID ?? "11111111-1111-1111-1111-111111111111";
const iridaNextAppId = process.env.IRIDA_NEXT_APP_ID;
const iridaNextUrl = process.env.IRIDA_NEXT_URL ?? "http://localhost:3000";
const port = Number(process.env.PORT ?? 5174);

if (!iridaNextAppId) {
  console.error(
    "Missing IRIDA_NEXT_APP_ID. Run register-irida-next-app.mjs first, then:",
  );
  console.error("  IRIDA_NEXT_APP_ID=<client_id> node server.mjs");
  process.exit(1);
}

// entra-local seeds a fixed "three-tier" OBO sample pair (see its src/store/seed.ts). Reusing them
// here stands in for "BDIP's SPA" (public client, this server's own frontend) and "BDIP's
// confidential middle-tier API" so this demo doesn't need to register any new BDIP-side apps.
const BDIP_SPA_APP_ID = "cccccccc-0000-0000-0000-000000000008";
const BDIP_MIDDLE_TIER_APP_ID = "cccccccc-0000-0000-0000-000000000009";
const BDIP_MIDDLE_TIER_SECRET = "obo-middle-tier-secret";

const redirectUri = `http://localhost:${port}/callback`;
const authorizeEndpoint = `${entraLocalUrl}/${tenantId}/oauth2/v2.0/authorize`;
const tokenEndpoint = `${entraLocalUrl}/${tenantId}/oauth2/v2.0/token`;

// Short-lived, in-memory PKCE-verifier store keyed by the `state` param round-tripped through the
// browser redirect — this demo has exactly one user at a time, so there's no need for a real
// session store or signed cookie.
const pendingLogins = new Map();

// The most recently obtained OBO access token (and the user it's for), kept in-memory so the
// "Create project" form on the success page can reuse it without a fresh sign-in round trip. As
// with `pendingLogins` above, this demo only ever has one signed-in user at a time.
let oboSession = null;

function base64url(buffer) {
  return buffer
    .toString("base64")
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "");
}

// `errorPage` below renders `error.message`, which can originate from the OAuth callback's
// attacker-controllable `error`/`error_description` query params (see `handleCallback`). Escape
// any value derived from request input (or any other untrusted response payload) before
// interpolating it into the HTML templates in this file, to avoid reflected XSS.
function escapeHtml(value) {
  return String(value)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function layout(title, body) {
  return `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<title>${title} — BDIP demo</title>
<style>
  body { font-family: system-ui, -apple-system, Segoe UI, Roboto, sans-serif; max-width: 640px;
         margin: 3rem auto; padding: 0 1.5rem; color: #1f2937; }
  h1 { font-size: 1.4rem; }
  .button { display: inline-block; padding: 0.65rem 1.1rem; background: #2563eb; color: #fff;
            font-weight: 600; text-decoration: none; border-radius: 0.5rem; letter-spacing: .25px; }
  button.button { border: none; cursor: pointer; font: inherit; }
  input[type="text"] { display: block; margin: 0.75rem 0; padding: 0.5rem 0.75rem; font-size: 1rem;
                        border: 1px solid #d1d5db; border-radius: 0.5rem; width: 100%;
                        box-sizing: border-box; }
  pre { background: #f3f4f6; padding: 1rem; border-radius: 0.5rem; overflow-x: auto; font-size: 0.85rem; }
  .step { margin: 1.5rem 0; padding-left: 1rem; border-left: 3px solid #d1d5db; }
  .step.done { border-left-color: #16a34a; }
  .step.error { border-left-color: #dc2626; }
  code { background: #f3f4f6; padding: 0.1rem 0.3rem; border-radius: 0.25rem; }
</style>
</head>
<body>
<h1>BDIP integration demo (Entra ID On-Behalf-Of)</h1>
<p>Simulates BDIP calling IRIDA Next's GraphQL API <strong>as the signed-in user</strong>,
instead of a shared service account, via Entra ID's On-Behalf-Of flow.</p>
${body}
</body>
</html>`;
}

function sendHtml(res, status, html) {
  res.writeHead(status, { "content-type": "text/html; charset=utf-8" });
  res.end(html);
}

function handleIndex(_req, res) {
  sendHtml(
    res,
    200,
    layout(
      "Sign in",
      `<p><a class="button" href="/login">Sign in with Entra ID</a></p>`,
    ),
  );
}

// Step 1: redirect the browser to Entra ID (PKCE authorization code, public client) so the user
// authenticates and consents as themselves — this is the part of the flow only a real browser
// (not a backend script) can do.
function handleLogin(_req, res) {
  const codeVerifier = base64url(randomBytes(32));
  const codeChallenge = base64url(
    createHash("sha256").update(codeVerifier).digest(),
  );
  const state = base64url(randomBytes(16));
  pendingLogins.set(state, { codeVerifier, createdAt: Date.now() });

  const url = new URL(authorizeEndpoint);
  url.searchParams.set("client_id", BDIP_SPA_APP_ID);
  url.searchParams.set("redirect_uri", redirectUri);
  url.searchParams.set("response_type", "code");
  url.searchParams.set(
    "scope",
    `api://${BDIP_MIDDLE_TIER_APP_ID}/access_as_user`,
  );
  url.searchParams.set("state", state);
  url.searchParams.set("code_challenge", codeChallenge);
  url.searchParams.set("code_challenge_method", "S256");
  // Always show the account picker, even if entra-local already has an active SSO session for a
  // previously chosen user — so "Start over" visibly lets you sign in again / switch accounts
  // instead of silently reusing whoever was picked last time.
  url.searchParams.set("prompt", "select_account");

  res.writeHead(302, { location: url.toString() });
  res.end();
}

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

// Calls IRIDA Next's GraphQL API as the signed-in user, using the OBO access token as a bearer
// token — exactly how BDIP's real middle-tier would issue both queries and mutations.
async function callGraphql(oboAccessToken, query, variables) {
  const response = await fetch(`${iridaNextUrl}/api/graphql`, {
    method: "POST",
    headers: {
      "content-type": "application/json",
      authorization: `Bearer ${oboAccessToken}`,
    },
    body: JSON.stringify({ query, variables }),
  });
  return { status: response.status, body: await response.json() };
}

// Reads and parses a `application/x-www-form-urlencoded` request body (there's no framework here
// to do this automatically, since this demo intentionally has no dependencies).
function readFormBody(req) {
  return new Promise((resolve, reject) => {
    let raw = "";
    req.on("data", (chunk) => {
      raw += chunk;
    });
    req.on("end", () => resolve(new URLSearchParams(raw)));
    req.on("error", reject);
  });
}

function errorPage(res, step, error) {
  sendHtml(
    res,
    502,
    layout(
      "Error",
      `<div class="step error"><strong>${step}</strong> failed:</div><pre>${escapeHtml(error.message)}</pre>` +
        `<p><a href="/">Start over</a></p>`,
    ),
  );
}

// Step 2+3+4: the browser lands back here with an authorization `code`. Everything from here on
// happens server-side, exactly as BDIP's real middle-tier would do it — the user never sees (or
// needs to see) an IRIDA Next credential.
async function handleCallback(req, res) {
  const url = new URL(req.url, redirectUri);
  const code = url.searchParams.get("code");
  const state = url.searchParams.get("state");
  const oauthError = url.searchParams.get("error");

  if (oauthError) {
    errorPage(
      res,
      "Sign-in",
      new Error(url.searchParams.get("error_description") ?? oauthError),
    );
    return;
  }

  const pending = state ? pendingLogins.get(state) : undefined;
  if (!code || !pending) {
    errorPage(res, "Sign-in", new Error("Missing or expired sign-in state."));
    return;
  }
  pendingLogins.delete(state);

  let userAccessToken;
  try {
    const tokenResponse = await postForm(tokenEndpoint, {
      grant_type: "authorization_code",
      client_id: BDIP_SPA_APP_ID,
      code,
      redirect_uri: redirectUri,
      code_verifier: pending.codeVerifier,
    });
    userAccessToken = tokenResponse.access_token;
  } catch (error) {
    errorPage(res, "Token exchange", error);
    return;
  }

  let oboAccessToken;
  let oboScope;
  try {
    const oboResponse = await postForm(tokenEndpoint, {
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      requested_token_use: "on_behalf_of",
      assertion: userAccessToken,
      client_id: BDIP_MIDDLE_TIER_APP_ID,
      client_secret: BDIP_MIDDLE_TIER_SECRET,
      // `access_as_user` is required for IRIDA Next to accept the token at all; `api` is also
      // requested so GraphqlPolicy#mutate? allows this token to perform mutations (e.g.
      // createProject below), exactly like a Personal Access Token with the `api` scope.
      scope: `api://${iridaNextAppId}/access_as_user api://${iridaNextAppId}/api`,
    });
    oboAccessToken = oboResponse.access_token;
    oboScope = oboResponse.scope;
  } catch (error) {
    errorPage(res, "On-Behalf-Of exchange", error);
    return;
  }

  let graphqlResult;
  try {
    graphqlResult = await callGraphql(
      oboAccessToken,
      "{ currentUser { id email } }",
    );
  } catch (error) {
    errorPage(res, "IRIDA Next GraphQL call", error);
    return;
  }

  const currentUser = graphqlResult.body?.data?.currentUser;
  oboSession = currentUser ? { oboAccessToken } : null;

  sendHtml(
    res,
    200,
    layout(
      "Success",
      `<div class="step done">Signed in and exchanged the user's token (scope: <code>${escapeHtml(oboScope)}</code>)</div>
<div class="step done">Called IRIDA Next's GraphQL API as the signed-in user (HTTP ${graphqlResult.status}):</div>
<pre>${escapeHtml(JSON.stringify(graphqlResult.body, null, 2))}</pre>
${
  currentUser
    ? `<div class="step">Create a project in <code>${escapeHtml(currentUser.email)}</code>'s own namespace, to show mutations work too (the path is auto-generated from the name, same as IRIDA Next's own UI):
<form method="POST" action="/create-project">
  <input type="text" name="name" placeholder="Project name" required>
  <button type="submit" class="button">Create project</button>
</form></div>`
    : ""
}
<p><a href="/">Start over</a></p>`,
    ),
  );
}

// Issues the `createProject` GraphQL mutation (see app/graphql/mutations/create_project.rb) as
// the signed-in user, reusing the OBO access token obtained during sign-in. With no `groupId`/
// `groupPuid` given, it defaults to the user's own namespace; with no `path` given, IRIDA Next
// auto-generates one from the name, exactly like creating a project from the IRIDA Next UI does.
async function handleCreateProject(req, res) {
  if (!oboSession) {
    errorPage(
      res,
      "Create project",
      new Error("Not signed in — start over and sign in first."),
    );
    return;
  }

  const form = await readFormBody(req);
  const name = form.get("name")?.trim();
  if (!name) {
    errorPage(res, "Create project", new Error("Project name is required."));
    return;
  }

  let graphqlResult;
  try {
    graphqlResult = await callGraphql(
      oboSession.oboAccessToken,
      `mutation($name: String!) {
        createProject(input: { name: $name }) {
          project { id name fullPath }
          errors { path message }
        }
      }`,
      { name },
    );
  } catch (error) {
    errorPage(res, "IRIDA Next GraphQL call", error);
    return;
  }

  sendHtml(
    res,
    200,
    layout(
      "Project created",
      `<div class="step done">Called IRIDA Next's <code>createProject</code> mutation as the signed-in user (HTTP ${graphqlResult.status}):</div>
<pre>${escapeHtml(JSON.stringify(graphqlResult.body, null, 2))}</pre>
<p><a href="/">Start over</a></p>`,
    ),
  );
}

const server = createServer((req, res) => {
  const path = new URL(req.url, redirectUri).pathname;
  if (path === "/") return handleIndex(req, res);
  if (path === "/login") return handleLogin(req, res);
  if (path === "/callback") return void handleCallback(req, res);
  if (path === "/create-project" && req.method === "POST") {
    return void handleCreateProject(req, res);
  }
  res.writeHead(404);
  res.end("Not found");
});

server.listen(port, () => {
  console.log(`BDIP demo app listening on http://localhost:${port}`);
  console.log(`Open it in a browser and click "Sign in with Entra ID".`);
});

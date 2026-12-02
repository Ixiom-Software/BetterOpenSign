// Vendored from BetterSignApps server/signInWithBetterIDButton/src/browser.js (commit a503245d).
// Don't edit here: change it there and run
//   node server/signInWithBetterIDButton/scripts/vendor.mjs <this folder> button
// --- end of vendoring note ---
// The browser half of "Sign in with BetterID": try the BetterID extension
// (a tap on the phone, no QR), and fall back to the passkey at bs-id.
//
//   extensionSignIn()       the extension path (extension-login-design.md §4.3,
//                           page messages §11.1)
//   startPasskeySignIn()    the passkey path: an authorization-code + PKCE
//   takePasskeyCallback()   redirect to bs-id and back (web-signin-design.md)
//   signInWithBetterID()    both: the extension if it's there, otherwise (or
//                           when the phone can't help) the passkey
//
// No earlier link is needed: when the extension is installed, the request
// goes to the phone, which asks "First sign-in to this site?" the first time
// and remembers the site after (passkey-free-web-signin.md §3.1). An older
// app or extension that only signs in to linked sites answers `no-link`, and
// this falls back to the passkey. Linking during a passkey sign-in ("Remember
// this browser" on bs-id's page, clients with `extensionLogin: true`) still
// works too.
//
// The page never talks to the relay or the phone: the extension does, and it
// takes the page's origin from the browser, not from the page. So this has to
// run in the site's own top-level page, not in an iframe from another origin.
//
// The site's server issues the challenge and checks the result (server.js
// verifyExtensionLogin); this file only carries them.

/**
 * Sign in through the BetterID extension.
 *
 *   rp            the site's bs-id client id (what the phone signs for)
 *   getChallenge  async () => challenge (base64url, 32 bytes) from the site's
 *                 server. Called only once the extension has answered, so
 *                 visitors without it cost the server nothing.
 *   complete      async ({ statement, vladSig, challenge }) => value: send them
 *                 to the site's server. Throw to fail. An error whose `code`,
 *                 `error` or `body.error` is "nearby-required" (the site wants
 *                 the phone nearby, and it wasn't) comes back as
 *                 { result: "unavailable", reason: "nearby-required" }, so the
 *                 caller offers the passkey.
 *   onStatus      optional (message) => void, for "Approve on your phone…"
 *   onlyIfPaired  optional: skip the request (reason "not-paired") unless the
 *                 extension says this browser is linked to the site or paired
 *                 with a phone (`paired: true`, which the extension tells only
 *                 IdP origins such as bs-id). Without it, only an explicit
 *                 `paired: false` skips the request.
 *
 * Resolves to one of
 *   { result: "ok", value }             complete() returned value
 *   { result: "unavailable", reason, detail? }
 *                                       use the passkey: no extension, not
 *                                       paired, no link (older app), phone
 *                                       offline, timed out, nearby-required,
 *                                       or the extension's own reason for an
 *                                       error ("rate-limited", "busy", …)
 *   { result: "denied" }                the user said no on the phone
 *   { result: "failed", error }         the server refused the sign-in
 *
 * Self-contained (no module-level references), so a server-rendered page can
 * inline it: see extensionSignInSource().
 */
export async function extensionSignIn({
  rp, getChallenge, complete, onStatus = () => {}, helloTimeoutMs = 1500, requestTimeoutMs = 130000, onlyIfPaired = false,
}) {
  const ask = (type, extra, timeoutMs) => new Promise((resolve) => {
    const id = crypto.randomUUID();
    const onMsg = (e) => {
      const d = e.data;
      if (e.source !== window || !d || d.source !== "bettersign-extension" || d.id !== id) return;
      window.removeEventListener("message", onMsg);
      clearTimeout(t);
      resolve(d);
    };
    const t = setTimeout(() => {
      window.removeEventListener("message", onMsg);
      resolve(null);
    }, timeoutMs);
    window.addEventListener("message", onMsg);
    window.postMessage({ source: "bettersign-page", id, type, ...extra }, window.location.origin);
  });

  const hello = await ask("bs-login/hello", { rp }, helloTimeoutMs);
  if (!hello) return { result: "unavailable", reason: "no-extension" };
  if (!hello.linked && (hello.paired === false || (onlyIfPaired && hello.paired !== true))) {
    return { result: "unavailable", reason: "not-paired" };
  }

  let challenge;
  try {
    challenge = await getChallenge();
  } catch (error) {
    return { result: "failed", error };
  }
  onStatus("Approve on your phone…");
  const r = await ask("bs-login/request", { rp, challenge }, requestTimeoutMs);
  if (!r) return { result: "unavailable", reason: "timeout" };
  if (r.result === "denied") return { result: "denied" };
  if (r.result !== "ok") {
    // An "error" says why in `reason` ("rate-limited", "busy", "not-paired",
    // "unreachable", …): pass it on. Otherwise the result is the reason
    // ("no-link", "timeout"), with the extension's `reason`, if any, as `detail`.
    const reason = r.result === "error" ? r.reason || "error" : r.result || "error";
    return { result: "unavailable", reason, ...(r.reason && r.reason !== reason ? { detail: r.reason } : {}) };
  }

  onStatus("Signing in…");
  try {
    return { result: "ok", value: await complete({ statement: r.statement, vladSig: r.vladSig, challenge }) };
  } catch (error) {
    const code = error && (error.code || error.error || (error.body && error.body.error));
    if (code === "nearby-required") return { result: "unavailable", reason: "nearby-required" };
    return { result: "failed", error };
  }
}

/**
 * extensionSignIn() as script text, for a server-rendered page with a strict
 * CSP (oauthService, apiDelegateService): put it inside the page's nonce'd
 * <script> and call `extensionSignIn({...})` after it.
 *
 * Don't inline `extensionSignIn.toString()` yourself: in a bundled Worker the
 * function's text isn't what's written here. esbuild (wrangler) keeps function
 * names by wrapping them in calls to its own `__name` helper, which the page
 * doesn't have, so the inlined code throws. This defines a do-nothing
 * `__name` first.
 */
export function extensionSignInSource() {
  return "const __name = (f) => f;\nconst extensionSignIn = " + extensionSignIn.toString() + ";";
}

// --- passkey (bs-id authorization code + PKCE) ------------------------------------

const FLOW_KEY = "bs_login_flow";

function b64url(bytes) {
  let s = "";
  bytes.forEach((b) => (s += String.fromCharCode(b)));
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

const randomB64url = (n) => b64url(crypto.getRandomValues(new Uint8Array(n)));

async function s256(verifier) {
  return b64url(new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(verifier))));
}

/**
 * Redirect to bs-id to sign in with the passkey (a public client: the site's
 * server exchanges the code with the verifier from takePasskeyCallback()).
 * Keeps state, nonce and the PKCE verifier in sessionStorage.
 *
 *   bsIdUrl      e.g. https://id.betterid.net
 *   clientId     the site's bs-id client id
 *   redirectUri  registered with bs-id for that client
 *   passkeyOnly  ask for bs-id's passkey page straight away (bs_passkey=1).
 *                Without it bs-id tries the extension first, from its own
 *                page; pass it when this page already tried the extension.
 */
export async function startPasskeySignIn({ bsIdUrl, clientId, redirectUri, scope = "openid", passkeyOnly = false }) {
  const flow = { state: randomB64url(32), nonce: randomB64url(16), verifier: randomB64url(32) };
  sessionStorage.setItem(FLOW_KEY, JSON.stringify(flow));
  const dest = new URL(bsIdUrl.replace(/\/$/, "") + "/authorize");
  dest.search = new URLSearchParams({
    response_type: "code",
    client_id: clientId,
    redirect_uri: redirectUri,
    scope,
    state: flow.state,
    nonce: flow.nonce,
    code_challenge: await s256(flow.verifier),
    code_challenge_method: "S256",
    ...(passkeyOnly ? { bs_passkey: "1" } : {}),
  }).toString();
  window.location.assign(dest.toString());
}

/** Whether this tab started a passkey sign-in that hasn't come back yet. */
export function hasPendingPasskeySignIn() {
  return sessionStorage.getItem(FLOW_KEY) !== null;
}

/**
 * Read bs-id's redirect back. `state` must match the sign-in this tab started;
 * only then is the stored flow used up (single use), whether bs-id returned a
 * code or an error. A redirect that doesn't match, such as a crafted
 * `?error=…&state=…` link, leaves a pending sign-in alone.
 * Returns { code, codeVerifier, nonce, redirectUri }, { error }, or
 * { error, foreign: true } when the redirect isn't this tab's sign-in.
 */
export function takePasskeyCallback(search, { redirectUri }) {
  const q = new URLSearchParams(search);
  let flow;
  try {
    flow = JSON.parse(sessionStorage.getItem(FLOW_KEY) || "");
  } catch {
    flow = null;
  }
  if (!flow || !flow.state || q.get("state") !== flow.state) {
    return { error: "This sign-in link has expired. Please try again.", foreign: true };
  }
  sessionStorage.removeItem(FLOW_KEY);
  if (q.get("error")) return { error: q.get("error_description") || q.get("error") };
  if (!q.get("code")) return { error: "BetterID returned no sign-in code." };
  return { code: q.get("code"), codeVerifier: flow.verifier, nonce: flow.nonce, redirectUri };
}

// --- both ---------------------------------------------------------------------------

/**
 * The "Sign in with BetterID" button: the extension if it can, the passkey
 * otherwise. Takes extensionSignIn()'s options plus startPasskeySignIn()'s
 * ({ bsIdUrl, clientId, redirectUri, scope }); `rp` defaults to clientId.
 *
 * Resolves like extensionSignIn(), except that "unavailable" never comes
 * back: the page is on its way to bs-id instead ({ result: "redirecting" }),
 * also when the site's server answered "nearby-required".
 */
export async function signInWithBetterID(opts) {
  const r = await extensionSignIn({ rp: opts.clientId, ...opts });
  if (r.result !== "unavailable") return r;
  // This page already tried the extension: bs-id's passkey page, not its
  // extension page.
  await startPasskeySignIn({ passkeyOnly: true, ...opts });
  return { result: "redirecting", reason: r.reason, ...(r.detail ? { detail: r.detail } : {}) };
}

/** @deprecated The pre-rename name of signInWithBetterID(), for copies vendored before it. */
export const signInWithBetterSign = signInWithBetterID;

// Shared Sign in with Apple helpers for the Edge Functions: the signed client secret and the two
// token calls. Secrets (set with `supabase secrets set`): APPLE_TEAM_ID, APPLE_KEY_ID, APPLE_CLIENT_ID
// (the app's bundle ID) and APPLE_PRIVATE_KEY (the .p8 contents). APPLE_BASE_URL exists so tests can
// point at a stub; leave it unset in real projects.

const b64url = (bytes: Uint8Array | string) => {
  const raw = typeof bytes === "string" ? new TextEncoder().encode(bytes) : bytes;
  return btoa(String.fromCharCode(...raw)).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
};

export type AppleConfig = { teamId: string; keyId: string; clientId: string; privateKey: string; baseUrl: string };

export function appleConfig(): AppleConfig | null {
  const teamId = Deno.env.get("APPLE_TEAM_ID");
  const keyId = Deno.env.get("APPLE_KEY_ID");
  const clientId = Deno.env.get("APPLE_CLIENT_ID");
  const privateKey = Deno.env.get("APPLE_PRIVATE_KEY");
  if (!teamId || !keyId || !clientId || !privateKey) return null;
  return { teamId, keyId, clientId, privateKey, baseUrl: Deno.env.get("APPLE_BASE_URL") ?? "https://appleid.apple.com" };
}

/** ES256 JWT Apple accepts as `client_secret`. Valid for five minutes; we mint one per call. */
export async function clientSecret(cfg: AppleConfig, now = Math.floor(Date.now() / 1000)): Promise<string> {
  const pem = cfg.privateKey.replace(/\\n/g, "\n").replace(/-----[A-Z ]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const header = b64url(JSON.stringify({ alg: "ES256", kid: cfg.keyId }));
  const claims = b64url(JSON.stringify({
    iss: cfg.teamId, iat: now, exp: now + 300, aud: "https://appleid.apple.com", sub: cfg.clientId,
  }));
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(`${header}.${claims}`));
  return `${header}.${claims}.${b64url(new Uint8Array(signature))}`;   // WebCrypto already yields the raw r||s form JWS wants
}

async function post(cfg: AppleConfig, path: string, params: Record<string, string>): Promise<Response> {
  const body = new URLSearchParams({ client_id: cfg.clientId, client_secret: await clientSecret(cfg), ...params });
  return await fetch(`${cfg.baseUrl}${path}`, {
    method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, body,
  });
}

/** Exchanges the one-time authorization code from sign-in for a long-lived refresh token. */
export async function exchangeCode(cfg: AppleConfig, code: string): Promise<string> {
  const res = await post(cfg, "/auth/token", { grant_type: "authorization_code", code });
  const json = await res.json().catch(() => ({}));
  if (!res.ok || typeof json.refresh_token !== "string") throw new Error(`apple token exchange failed: ${res.status} ${json.error ?? ""}`);
  return json.refresh_token;
}

/** Revokes the refresh token, which ends the app's link to the person's Apple ID. */
export async function revoke(cfg: AppleConfig, refreshToken: string): Promise<void> {
  const res = await post(cfg, "/auth/revoke", { token: refreshToken, token_type_hint: "refresh_token" });
  if (res.ok) return;
  const json = await res.json().catch(() => ({}));
  if (json.error === "invalid_grant") return;   // already revoked: nothing left to do
  throw new Error(`apple revoke failed: ${res.status} ${json.error ?? ""}`);
}

// apple-token — stores the person's Sign in with Apple refresh token so account deletion can revoke it.
//
// The app posts { authorizationCode } right after signing in. This function exchanges the code with Apple
// and saves the refresh token in apple_tokens (service role only). Best effort: the app ignores failures,
// and sign-in never waits on it.
//
// Deploy:  supabase functions deploy apple-token      (JWT verification stays on: only signed-in people)

import { createClient } from "jsr:@supabase/supabase-js@2";
import { appleConfig, exchangeCode } from "../_shared/apple.ts";

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method" }, 405);
  const url = Deno.env.get("SUPABASE_URL")!;
  const anon = Deno.env.get("SUPABASE_ANON_KEY")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const auth = req.headers.get("Authorization") ?? "";

  const asUser = createClient(url, anon, { global: { headers: { Authorization: auth } }, auth: { persistSession: false } });
  const { data: { user }, error: userError } = await asUser.auth.getUser();
  if (userError || !user) return json({ error: "not signed in" }, 401);

  const { authorizationCode } = await req.json().catch(() => ({}));
  if (typeof authorizationCode !== "string" || authorizationCode.length === 0) return json({ error: "authorizationCode required" }, 400);

  const cfg = appleConfig();
  if (!cfg) return json({ error: "apple secrets not configured" }, 503);

  try {
    const refreshToken = await exchangeCode(cfg, authorizationCode);
    const admin = createClient(url, serviceKey, { auth: { persistSession: false } });
    const { error } = await admin.from("apple_tokens").upsert({ auth_user_id: user.id, refresh_token: refreshToken });
    if (error) return json({ error: "could not store token" }, 500);
    return json({ stored: true });
  } catch (e) {
    console.error(String(e));
    return json({ error: "apple exchange failed" }, 502);
  }
});

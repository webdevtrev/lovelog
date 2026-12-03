// delete-account — deletes the signed-in person's account.
//
// 1. Revokes their Sign in with Apple refresh token (App Review 5.1.1(v) and Apple's rules require it).
//    If Apple can't be reached the account is NOT deleted, so the person can simply retry.
//    No stored token (older sessions, or Apple secrets not set) means there is nothing to revoke.
// 2. Calls delete_my_account() as the person, so every rule in the database (tombstone, shared history,
//    photo queue) runs under their own identity. That also deletes the auth user and the stored token.
//
// Deploy:  supabase functions deploy delete-account      (JWT verification stays on)

import { createClient } from "jsr:@supabase/supabase-js@2";
import { appleConfig, revoke } from "../_shared/apple.ts";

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

  const admin = createClient(url, serviceKey, { auth: { persistSession: false } });
  const { data: row, error: readError } = await admin.from("apple_tokens").select("refresh_token").eq("auth_user_id", user.id).maybeSingle();
  if (readError) return json({ error: "could not read token" }, 500);

  if (row) {
    const cfg = appleConfig();
    if (!cfg) return json({ error: "apple secrets not configured" }, 503);
    try {
      await revoke(cfg, row.refresh_token);
    } catch (e) {
      console.error(String(e));
      return json({ error: "apple revoke failed" }, 502);
    }
  }

  const { error } = await asUser.rpc("delete_my_account");
  if (error) {
    console.error(error.message);
    return json({ error: "delete failed" }, 500);
  }
  return json({ deleted: true });
});

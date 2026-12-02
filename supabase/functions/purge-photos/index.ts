// purge-photos — deletes review photo files whose rows are gone.
//
// Runs on a schedule (see 0006_schedule_photo_purge.sql). Each run:
//   1. claim_photo_purge_batch() sweeps orphaned uploads into the queue and
//      hands out up to 500 paths
//   2. remove them from the review-photos bucket, 100 at a time
//   3. complete_photo_purge() drops the ones Storage confirmed
// Paths that fail stay claimed and are retried after 15 minutes.
//
// Deploy:  supabase functions deploy purge-photos --no-verify-jwt
// (the function checks the service-role key itself, so the anon key can't trigger it)

import { createClient } from "jsr:@supabase/supabase-js@2";

const BUCKET = "review-photos";
const BATCH = 500;      // paths claimed per round
const CHUNK = 100;      // paths per Storage remove() call
const MAX_ROUNDS = 10;  // cap work per invocation

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !serviceKey) return json({ error: "missing env" }, 500);

  if (req.headers.get("Authorization") !== `Bearer ${serviceKey}`) {
    return json({ error: "forbidden" }, 403);
  }

  const supabase = createClient(url, serviceKey, { auth: { persistSession: false } });

  let removed = 0;
  let failed = 0;

  for (let round = 0; round < MAX_ROUNDS; round++) {
    const { data, error } = await supabase.rpc("claim_photo_purge_batch", { p_limit: BATCH });
    if (error) return json({ error: `claim failed: ${error.message}`, removed, failed }, 500);

    const paths = (data ?? []) as string[];
    if (paths.length === 0) break;

    for (let i = 0; i < paths.length; i += CHUNK) {
      const chunk = paths.slice(i, i + CHUNK);

      // remove() treats already-missing files as success, so retries are safe.
      const { error: removeError } = await supabase.storage.from(BUCKET).remove(chunk);
      if (removeError) {
        console.error("storage remove failed", removeError.message, chunk.length);
        failed += chunk.length;
        continue;
      }

      const { error: completeError } = await supabase.rpc("complete_photo_purge", { p_paths: chunk });
      if (completeError) {
        console.error("complete failed", completeError.message);
        failed += chunk.length;
        continue;
      }
      removed += chunk.length;
    }

    if (paths.length < BATCH) break;
  }

  console.log(JSON.stringify({ removed, failed }));
  return json({ removed, failed });
});

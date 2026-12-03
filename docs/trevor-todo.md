# Trevor's to-do list

Things only you can do. Claude can't reach the Apple portal, the Supabase dashboard or your secrets. Updated 2026-12-02, after Phase 0.

## 1. Supabase projects (P0.2)

- [x] Create one Supabase project: **dev** (`lovelog`, ref `uwwylqjbdbnwkuynskrt`, us-east-2). Prod waits until the app is headed for the App Store, so for now dev is the only hosted project.
- [x] `supabase link` the dev project (done 2026-12-02; the link state in `supabase/.temp` is gitignored). Claude's sessions never link or push to a prod project when one exists later.
- [ ] Read the seven migrations in `supabase/migrations/`, especially `20261202000700_schema_gaps.sql` (RLS, RPC and privilege changes).
- [x] Push to **dev**: all seven migrations applied in order on 2026-12-02. Checked afterwards: all 16 public tables have RLS, `anon` holds no table privileges or function execute rights, `authenticated` has no TRUNCATE/REFERENCES/TRIGGER, the `review-photos` bucket is private, the palette and categories rows are in, and the `purge-review-photos` cron job is active. `supabase test db --linked` doesn't work (pgTAP isn't installed on the hosted project and the runner misbehaves), so the 402 tests run locally only.
- [ ] Point the app at the hosted dev project when you want to try it on a device: put its URL and anon key in `ios/Config/Dev.xcconfig` (gitignored). It currently holds the local stack's values, which the contract tests and Maestro need, so keep the hosted values in a separate file or swap them back afterwards. Leave `Prod.xcconfig` as placeholders until prod exists. Use `$(SLASH)$(SLASH)` in URLs; see `Example.xcconfig`.

## 2. Photo purge job (migration 0600)

- [x] `pg_cron` and `pg_net` enabled themselves during the push.
- [x] (done 2026-12-02) Create the two Vault secrets named in the header of `20261202000600_schedule_photo_purge.sql` (`project_url`, `service_role_key`) on the dev project (and on prod later).
- [x] (done 2026-12-02; manual call returned 200, removed 0) Deploy the `purge-photos` Edge Function (`supabase functions deploy purge-photos`).
- [x] The `purge-review-photos` cron job exists and is active (secrets and deploy are in; check `cron.job_run_details` after the first hourly run).

## 3. Sign in with Apple (P0.10)

Follow `docs/apple-signin.md`.

- [ ] Apple Developer: App ID `webdevtrev.Lovelog` with Sign in with Apple, App Group `group.com.webdevtrev.lovelog`, signing for team `6ZF4B2HB26`.
- [x] (done; key is in the gitignored `secrets/` folder) Create the Sign in with Apple key (`.p8`; never commit it) and note the Key ID and Team ID.
- [ ] Turn on the Apple provider in the dev Supabase project: Enabled, Client IDs `webdevtrev.Lovelog,com.webdevtrev.lovelog`, Secret Key empty (details in `docs/apple-signin.md`). Repeat for prod later.
- [ ] Registered App IDs for the widget and tests: Xcode's automatic signing should register `webdevtrev.Lovelog.widgets` on first device build; check it has the App Group.
- [x] (done 2026-12-03) Set the Edge Function secrets for `apple-token` and `delete-account` on the dev project: `supabase secrets set APPLE_TEAM_ID=6ZF4B2HB26 APPLE_KEY_ID=DDCF7X2GBF APPLE_CLIENT_ID=webdevtrev.Lovelog APPLE_PRIVATE_KEY="$(cat secrets/AuthKey_DDCF7X2GBF.p8)"` (Claude never sees the `.p8`). Without them, accounts that signed in with Apple can't be deleted (the function refuses rather than skip the revoke).
- [x] (done 2026-12-03) Deploy both: `supabase functions deploy apple-token delete-account` (JWT verification stays on; unlike `purge-photos`, no `--no-verify-jwt`).
- [ ] Try a real Sign in with Apple and account delete on a device (the functions have only been tested against a stub Apple server).

## 4. Local tools

- [ ] Xcode → Settings → Intelligence → turn on external agents, so the `xcode` MCP works.
- [ ] Keep disk space in mind (about 3 GB free). Run `supabase stop` when you're done working.
- [ ] Docker socket for new shells: `export PATH="$HOME/.orbstack/bin:$PATH" DOCKER_HOST=unix://$HOME/.orbstack/run/docker.sock`.
- [ ] If you want the claude-design connection back, run `/design-login` (it was rejected with a 403).

## 5. Git and CI

- [ ] Decide whether Claude should commit Phase 0 (task-ID prefixed messages, P0.1 through P0.11). The app icon PNGs are still untracked.
- [ ] Push to GitHub and watch the first CI run (`.github/workflows/ci.yml`). The `macos-26` runner and the `Dev.xcconfig` substitution step are unverified.

## 6. Decisions still open (from `docs/data-model.md`)

- [ ] Published posts of a deleted account stay up for now; revisit before launch.
- [ ] The community average may include the original couple's ratings; confirm before Phase 7.
- [ ] Either partner can delete a shared memory; the app must confirm clearly.
- [ ] `suspended_at` is readable by everyone on `profiles`; fixing it is deferred to Phase 6.
- [ ] Admins read every idea through the blanket `is_admin()` clause in `ideas: read`; confirm that's acceptable.

## 6b. From Phase 2 (2026-12-03)

- [ ] The mockups say "Sam already reviewed" before you've saved yours, but row-level security hides that fact. The app says the partner's review stays hidden instead. Showing "already reviewed" needs a new migration (a small RPC returning only yes/no); decide if you want it.
- [ ] Memories lists dates **you** have reviewed (the Memories mockup says "only fully reviewed dates"; flow 2 and the plan's "my rating" point the other way). Confirm.
- [ ] A partner on this phone has no way to review until Phase 3, so the Review list and dot count only your own reviews for now.
- [ ] Saved reviews can't be edited yet (not listed in any Phase 2 task).
- [ ] Device checks: airplane mode on every tab, calendar permission, camera-roll photos (HEIC), VoiceOver.
- [ ] The gold tab dot is styled through UIKit appearance; this wasn't checked against Apple's docs through the Xcode MCP (it's still off).
- [ ] If `supabase start` fails pulling `postgrest:v17.1`, move `supabase/.temp/rest-version` aside, start, then put it back. A storage image older than its database makes photo uploads fail with `42P10`; `supabase stop && supabase start` fixes it.

- [ ] Colors: "completed" badges are always rose, and the dinner and outdoors category badges are rose and teal, as in the mockup. Those are the two person colors, so on Sam's phone "completed" shows in Jordan's color. Keep or change?
- [ ] The local stack runs PostgREST 14; the hosted dev project reports 17. The Plan and Memories queries are only verified locally.
- [ ] The CI workflow now adds a photo, serves functions and resets the database before each flow. It has never run on GitHub.

## 7. Before any release

- [ ] Create the prod Supabase project, push the migrations after reading them, repeat the Vault secrets, Apple provider and Edge Function deploys there, and fill in `Prod.xcconfig`.
- [ ] Real-device testing (Sign in with Apple, photos, VoiceOver, Dynamic Type XL, airplane mode, small screen).
- [ ] Never ship the debug `-uiTestUser` sign-in. It is compiled out of Release builds; check that once on a Release archive.

## How to use this list

Claude keeps working through the plan in order and skips the items above. Tell it when one is done and it will pick up what that unlocks.

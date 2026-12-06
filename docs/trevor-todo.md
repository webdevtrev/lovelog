# Trevor's to-do list

Things only you can do. Claude can't reach the Apple portal, the Supabase dashboard or your secrets. Updated 2026-12-02, after Phase 0.

## 1. Supabase projects (P0.2)

- [x] Create one Supabase project: **dev** (`lovelog`, ref `uwwylqjbdbnwkuynskrt`, us-east-2). Prod waits until the app is headed for the App Store, so for now dev is the only hosted project.
- [x] `supabase link` the dev project (done 2026-12-02; the link state in `supabase/.temp` is gitignored). Claude's sessions never link or push to a prod project when one exists later.
- [ ] Read the seven migrations in `supabase/migrations/`, especially `20261202000700_schema_gaps.sql` (RLS, RPC and privilege changes).
- [x] Push to **dev**: all seven migrations applied in order on 2026-12-02. Checked afterwards: all 16 public tables have RLS, `anon` holds no table privileges or function execute rights, `authenticated` has no TRUNCATE/REFERENCES/TRIGGER, the `review-photos` bucket is private, the palette and categories rows are in, and the `purge-review-photos` cron job is active. `supabase test db --linked` doesn't work (pgTAP isn't installed on the hosted project and the runner misbehaves), so the 402 tests run locally only.
- [x] Hosted dev settings live in `ios/Config/DevHosted.xcconfig` (gitignored), used by `Release-Dev`, so a Dev-scheme archive talks to hosted dev while Debug builds stay local. To try hosted dev on a device from Xcode, copy its values into `Dev.xcconfig` temporarily. Leave `Prod.xcconfig` as placeholders until prod exists.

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

- [ ] **Choose where Maestro and the database-backed Swift tests run in CI.** GitHub's Apple silicon runners have no Docker, so CI now runs only pgTAP and the Swift tests that need no database. Options: a self-hosted runner on your Mac (risky on a public repo: never let `pull_request` runs use it), or an Intel macOS runner with colima if one is still offered. Until then run the flows locally.
- [ ] Decide whether Claude should commit Phase 0 (task-ID prefixed messages, P0.1 through P0.11). The app icon PNGs are still untracked.
- [x] First push and CI run (2026-12-03): it failed on table privileges (section 6f) and on the macOS runner having no Docker. The reworked workflow hasn't run on GitHub yet.

## 6. Decisions still open (from `docs/data-model.md`)

- [ ] Published posts of a deleted account stay up for now; revisit before launch.
- [ ] The community average may include the original couple's ratings; confirm before Phase 7.
- [ ] Either partner can delete a shared memory; the app must confirm clearly.
- [ ] `suspended_at` is readable by everyone on `profiles`; fixing it is deferred to Phase 6.
- [ ] Admins read every idea through the blanket `is_admin()` clause in `ideas: read`; confirm that's acceptable.

## 6b. From Phase 2 (2026-12-03)

- [x] "Sam already reviewed": yes (decided 2026-12-03). Built as `reviewed_by()`.
- [x] `20261203000100_review_status.sql` (0008) pushed to dev 2026-12-03.
- [x] Memories lists dates you've reviewed; a partner who still owes a review finds it in their Review tab (confirmed 2026-12-03).
- [x] A partner on this phone can review (Phase 3 hand-off); the Review list and dot include them after your own review.
- [ ] Saved reviews can't be edited yet (not listed in any Phase 2 task).
- [ ] Device checks: airplane mode on every tab, calendar permission, camera-roll photos (HEIC), VoiceOver.
- [ ] The gold tab dot is styled through UIKit appearance; this wasn't checked against Apple's docs through the Xcode MCP (it's still off).
- [ ] If `supabase start` fails pulling `postgrest:v17.1`, delete `supabase/.temp/rest-version` (`supabase link` may write it again). A storage image older than its database makes photo uploads fail with `42P10`; `supabase stop && supabase start` fixes it.

- [x] Badge colors: completed and category badges are gray for now (decided 2026-12-03); revisit later (GitHub issue).
- [ ] The local stack runs PostgREST 14; the hosted dev project reports 17. The Plan and Memories queries are only verified locally.
- [ ] The Maestro flows have never run in CI (see section 5).

## 6c. From Phases 3 and 4 (2026-12-03)

- [ ] Try Sign in with Apple on the simulator: sign the simulator into an Apple Account (Settings), run `LoveLog-Dev` without `-uiTestUser`, tap the button. Not yet tried by anyone. Local accounts vanish on `supabase db reset`, and local account deletion refuses them (no Apple secrets locally).
- [ ] The claim accept screen explains the sync but shows no counts: the invitee can't read the phone profile's data before accepting.
- [ ] The share step says "share more later from the Us tab" (the mockup says "from an idea's detail"). Partner search is by handle only.
- [ ] Pairing on two real devices: nothing is pushed, so the other phone notices on next open or pull-to-refresh.

## 6d. From Phase 5 (2026-12-03)

- [x] `20261203000200_discover.sql` (0009) pushed to dev 2026-12-03. It replaced `discover_ideas` (adds a category, leaves out your own couple's dates), hides the community average from a participant who hasn't reviewed, and lets either former partner unpublish.
- [ ] **Choose a support address** and put `SUPPORT_EMAIL = ...` in `Prod.xcconfig` (and `Dev.xcconfig` to see it). The repo is public, so don't use a personal address you want kept private. Until then About says none is set up.
- [ ] **Partner photo consent has no switch yet.** The database lets a partner's photo be published only if its author marked it shareable, and no screen sets that, so a real partner's photos show locked. Decide where the author grants it.
- [ ] No screen lists or undoes blocks yet (not in any task).
- [ ] Discover says "shared by Jordan", not "Jordan & Sam": strangers can't read who a couple is.

## 6f. Table privileges (2026-12-03)

- [x] `20261203000300_explicit_privileges.sql` (0010) pushed to dev 2026-12-03 and checked with a read-only query: table and column privileges match local, `anon` holds none. The migrations before it relied on the environment's default table privileges, which were broader on dev than on the older local image; dev had no users. The earlier dev check (section 1) didn't look at insert, update or delete.

## 6e. From Phase 8 (2026-12-03)

- [ ] **P8.3 is only partly done:** text contrast is open (below) and widget VoiceOver labels wait for Phase 7. The `LoveLog-Audit` scheme passes because its filter only fails on unlabeled or too-small controls, not contrast.
- [x] Community is on in Debug and in Release-Dev (the Dev-scheme TestFlight archive, 2026-12-06), so you can try Discover and Publish on a phone. Release-Prod stays off until the admin site exists.
- [ ] **Text contrast of clay rose.** Text buttons in rose on the paper background come out about 4.1:1; WCAG asks 4.5:1 for normal-size text. Fixing it means darkening rose (or not using it for small text): your design call. Xcode's audit also flags disabled Save buttons (exempt) and rows sitting under the tab bar (false alarms), and a clipped "New idea" title and Title field at large audit sizes worth a look on a device.
- [ ] **P8.4 performance** (device only): Instruments on Memories and Discover scrolling, cold start under 1.5 s on an iPhone 12. Lists now decode smaller thumbnails.
- [ ] **P8.5:** the icon, launch background and name are in; the trademark check on "Love Log" is still yours.
- [ ] **Phase 8 "done when":** push to GitHub so the flows can run nightly for a week, then walk the device checklist (SE-size screen, iOS 26 and 27, VoiceOver, Dynamic Type XL, airplane mode).
- [ ] Hang and crash reports are written to `Application Support/diagnostics.log` on the device; nothing is sent anywhere.
- [ ] Skipped by your call: Phase 6 (admin site, cleanup jobs) and Phase 7 (widgets, Siri). The plan lists widgets and Siri as shipping in 1.0, so decide whether 1.0 changes or they come back before release. The empty widget extension target is still in the project.

## 6g. TestFlight (2026-12-03)

- [x] Release builds use hosted dev; privacy manifest added; main app icon made opaque (corners filled to match its background: re-export a square one from your design tool if you'd rather); placeholder widget left out; export compliance declared (HTTPS only, confirm that's right).
- [ ] Sign into your developer account in Xcode → Settings → Accounts (no signing certificate on this Mac yet).
- [ ] App Store Connect: find or create the `webdevtrev.Lovelog` record. The build is 1.0 (1); raise the build number if that was ever uploaded.
- [ ] Archive the `LoveLog-Dev` scheme for "Any iOS Device", upload, add internal testers (iOS 26+).
- [ ] Turn off the Email provider on the dev project (the app only uses Apple).
- [ ] On a real phone: Sign in with Apple, account deletion, photos, pairing between two phones.

## 7. Before any release

- [ ] **Community is blocked on the admin site (Phase 6, deferred).** The plan ships Discover and Publish only with report, block, the admin queue and a support contact all working. Until then they stay off in Release-Prod (`COMMUNITY_ENABLED = NO`); Release-Dev, used only for your own TestFlight testing against hosted dev, has them on. **Do not invite outside testers on a Release-Dev build while it has no admin queue or support email.**
- [ ] Create the prod Supabase project, push the migrations after reading them, repeat the Vault secrets, Apple provider and Edge Function deploys there, and fill in `Prod.xcconfig`.
- [ ] Real-device testing (Sign in with Apple, photos, VoiceOver, Dynamic Type XL, airplane mode, small screen).
- [ ] Never ship the debug `-uiTestUser` sign-in. It is compiled out of Release builds; check that once on a Release archive.

## How to use this list

Claude keeps working through the plan in order and skips the items above. Tell it when one is done and it will pick up what that unlocks.

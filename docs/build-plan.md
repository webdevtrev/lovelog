# Love Log — Build Plan (SwiftUI + Supabase)

Dec 2, 2026 · Trevor · Live version: https://claude.ai/artifact/NPh5pUKNivgqywq4BZFkXx (this file is a snapshot; re-export it when the live plan changes)

## What this plan locks

Love Log is a native SwiftUI app on the Supabase backend already designed and tested in `docs/data-model.md` (migrations in `supabase/migrations/`). This plan replaces the client half of the old 70-ticket backlog and the earlier Expo draft; the backend, admin site and phase order carry over.

**Why SwiftUI:** Claude Code writes most of the code, so learning Swift costs little time. Widgets, Siri (App Intents) and Apple's on-device AI are native here, with no alpha wrappers, and the app needs only two outside packages.

**What it costs:** no Android without a second app; you review Swift you're still learning; and Supabase generates TypeScript types only, so the Swift models are guarded by a contract test instead.

| Decision | Choice | Why |
| --- | --- | --- |
| Platform | iPhone only (iOS 27 runs it resizable on iPad and iPhone Mirroring for free) | Outline is iOS-first |
| Minimum iOS | 26.0 | Liquid Glass, Foundation Models and current App Intents everywhere; iOS 27 extras behind availability checks |
| Language | Swift 6, strict concurrency, SwiftUI + Observation | Current Apple defaults; Claude writes them well |
| Tooling | Xcode 27 | Current release; built-in agent tools for Claude Code |
| Backend | Supabase migrations as written | Already tested; rules live in RPCs and RLS, not the app |
| Data access | `supabase-swift` behind one API layer; fetch-on-appear + pull-to-refresh; no local database in MVP | Matches the outline's no-realtime decision |
| Outside packages | `supabase-swift`, Nuke (image cache); test-only `swift-snapshot-testing` | Everything else is Apple's |
| Repo | One git repo: `ios/`, `supabase/`, `admin/`, `maestro/`, `docs/` | One place for Claude Code to read |
| Version 1.0 scope | Full loop, pairing, phone-only partner, community, plus two widgets and three Siri actions | Native widgets and simple intents are cheap enough to ship at launch |
| After launch | On-device AI features | Optional, and only on Apple Intelligence phones |

**Schema gaps found while planning (fix in Phase 0):**

- Ideas RLS ignores `visibility = 'private'`; add it before any screen reads ideas.
- No `search_profiles(query)` or `handle_available(handle)` RPC yet; pairing search and onboarding need both.
- Discover's "Nearest" sort needs device location, which the old privacy plan said you'd never collect. Ask when-in-use only on that screen, never store it, and declare it as not linked to the user.

## Tech stack

Almost everything is an Apple framework; the only outside code is `supabase-swift` and Nuke, added through Swift Package Manager.

| Area | Choice | Notes |
| --- | --- | --- |
| Language | Swift 6, strict concurrency | `@MainActor` stores, `async` API calls |
| UI | SwiftUI | System `TabView` gives the Liquid Glass tab bar; sheets with `presentationDetents` |
| State | Observation (`@Observable`) | One store per feature + a `SessionStore` in the environment |
| Backend client | `supabase-swift` | Auth, PostgREST, Storage, Functions; session kept in the Keychain |
| Models | `Codable` structs mirroring tables and RPC results | Snake-case decoding; a contract test decodes seed data so schema drift fails CI |
| Sign in | AuthenticationServices `SignInWithAppleButton` + CryptoKit nonce → `signInWithIdToken` | Save Apple's name on first sign-in only ([Supabase guide](https://supabase.com/docs/guides/auth/social-sign-in/auth-apple?platform=swift)) |
| Fonts | Fraunces, Inter, IBM Plex Mono bundled | `Font.custom(_:size:relativeTo:)` so Dynamic Type works |
| Drawing | SwiftUI shapes, `AngularGradient` | Seam ring, stars |
| Review dot | `UITabBarAppearance` badge color + dot | Quiet gold dot, not a red number |
| Photos in | `PhotosPicker` (max 6) + ImageIO | Downsample long edge to 2000 px, JPEG 0.75, metadata dropped on write |
| Photos out | Nuke with signed URLs | Cache key = storage path, so a fresh signed URL still hits cache |
| Maps + place search | MapKit for SwiftUI + `MKLocalSearchCompleter` | No key, no location permission for search |
| Device location | Core Location, when-in-use, only on Discover "Nearest" | Never stored |
| Calendar | EventKit write-only access | "Add to Calendar" on planned dates |
| Widgets | WidgetKit + App Group snapshot | Ships in 1.0 |
| Siri | App Intents | Three actions in 1.0; tested with AppIntentsTesting |
| On-device AI | Foundation Models + Vision | After launch |
| Purchases | StoreKit 2 | For the one-time unlock, whenever you add it |
| Haptics | `.sensoryFeedback` | Star taps, "We did this" |
| Crash reports | Xcode Organizer + MetricKit | No third-party SDK, nothing extra on the privacy label |
| Builds and TestFlight | Xcode Cloud | Archives, signing, TestFlight upload |
| CI | GitHub Actions on macOS | pgTAP, Swift tests, Maestro |
| Admin site | Next.js + `@supabase/ssr` on Vercel | Section "Admin site" |
| Edge Functions | Deno; `purge-photos` written | Apple-token functions to add in Phase 1 |

## Repo and architecture

Views never call Supabase directly: each feature's store calls one typed API layer in `Data/API`, so every rule-bearing call lives in one place Claude and you can review.

```text
love-log/
  CLAUDE.md                 rules + commands for every Claude Code session
  docs/                     this plan, data-model.md, design/, apple-signin.md, moderation.md
  ios/
    project.yml             XcodeGen spec (the .xcodeproj is generated, never hand-edited)
    Config/                 Dev.xcconfig, Prod.xcconfig (gitignored), Example.xcconfig
    LoveLog/
      App/                  LoveLogApp, RootView, SessionStore
      DesignSystem/         tokens, fonts, components, catalog view (debug only)
      Features/             Auth, Onboarding, Plan, Review, Memories, Discover, Us, Pairing
      Data/
        Models/             Codable structs
        API/                IdeasAPI, ReviewsAPI, PairingAPI, CommunityAPI, AccountAPI
        ImagePipeline/      pick, downsample, upload, cache
        Snapshot/           App Group JSON for widgets and Siri
      Intents/              App Intents (Add a date idea, We did it, Next date)
      Resources/            fonts, assets, Localizable.xcstrings
    LoveLogWidgets/         widget extension
    LoveLogTests/           Swift Testing, snapshot tests, model contract test
  maestro/
    flows/                  one YAML file per end-to-end flow
    partner/                small script that acts as the second person through the API
  admin/                    Next.js moderation site
  supabase/
    migrations/  functions/purge-photos/  tests/  seed.sql
```

**Rules that keep it simple**

- **One API function per RPC or query.** `PairingAPI.sendRequest(to:claims:)` and so on; each returns typed models and throws a small `AppError` (network, notAllowed, conflict, unknown).
- **Feature stores own screen state.** `@Observable @MainActor` classes with a `Loadable<T>` state (idle, loading, loaded, failed), fetch-on-appear with 60-second staleness, pull-to-refresh.
- **Mutations say what they invalidate.** Completing an idea marks Plan, Review and the tab dot stale; tabs refetch when they next appear.
- **`SessionStore` is the only global state:** session, my profile, active couple, partner, and the offline partner I manage.
- **"Acting as" lives in the review flow only;** reviewing as the offline partner passes their id as `author_id`.
- **Colors come from profiles, never cached on ideas,** so a color swap repaints everything after refresh.
- **Every tappable element gets an `accessibilityIdentifier` and a VoiceOver label** (Maestro and VoiceOver both rely on them).
- **Debug-only test sign-in.** A launch argument signs in a seeded account against local Supabase; it is compiled out of release builds and a CI check confirms it.

## Design references

Every screen has a mockup in the [Love Log Design](https://claude.ai/artifact/YGdCnWPaVCd5hXNsfXdyMJ) artifact, rendered to PNG in `docs/design/screens/` (index in `docs/design/README.md`). Where a mockup and this plan disagree, the plan wins.

| Page | In the repo | Build tasks |
| --- | --- | --- |
| Auth & onboarding | `docs/design/screens/auth-onboarding.png` | P1.1–P1.3 |
| Pairing states | `docs/design/screens/pairing.png` | P3.1–P3.4, P3.7, P3.9 |
| Plan | `docs/design/screens/plan.png` | P2.3–P2.5, P4.4 |
| Review | `docs/design/screens/review.png` | P2.7–P2.8, P3.6, P4.2 |
| Memories | `docs/design/screens/memories.png` | P2.9–P2.10, P3.9, P4.3, P5.1–P5.2 |
| Discover | `docs/design/screens/discover.png` | P5.3–P5.6 |
| Us | `docs/design/screens/us.png` | P1.5, P3.1–P3.3, P3.5, P3.8–P3.9 |
| Edit profile | `docs/design/screens/edit-profile.png` | P1.4, P3.8 |
| Design system | `docs/design/screens/design-system.png` | P0.8–P0.9 |

Not drawn yet: widgets, Siri result cards and the admin site. Draw them before Phases 6 and 7, or build from the design system.

## Build phases

Ten phases to the App Store plus one after launch, built in order; each ends with a build you could put on TestFlight. Task IDs (`P2.4`) go in commit messages, and each phase names the Maestro flows that must pass before it's done.

### Phase 0 — Foundations

- [x] **P0.1 Repo + `CLAUDE.md`.** Layout above; `CLAUDE.md` holds the product rules, architecture rules and commands.
- [ ] **P0.2 Supabase environments.** `love-log-dev` and `love-log-prod`; `supabase init` + link dev; local stack with `supabase start`.
- [x] **P0.3 Migrations in.** Copy the six tested migrations (`0001`–`0006` from the `love-log-db` files) into `supabase/migrations/` with Supabase timestamp names, keeping their order; `supabase db reset` runs clean.
- [x] **P0.4 Schema fixes.** New migration: honor `visibility = 'private'` in ideas RLS; add `search_profiles(query)` and `handle_available(handle)`; add a service-only `apple_tokens` table for Sign in with Apple revocation (P1.5).
- [x] **P0.5 pgTAP suite.** Port the scenario scripts from the data-model work (pairing, claim, archive, review gating, moderation, deletion, storage) — or write fresh cases from `docs/data-model.md` if you don't have them — (pairing, claim, archive, review gating, moderation, deletion, storage) into pgTAP files in `supabase/tests/`; `supabase test db` green from a fresh reset.
- [x] **P0.6 Xcode project via XcodeGen.** App target (iOS 26, Swift 6), widget extension target, App Group, Sign in with Apple capability, Dev/Prod schemes reading `.xcconfig`; SwiftPM: `supabase-swift`, Nuke, `swift-snapshot-testing` (tests only).
- [x] **P0.7 Data layer skeleton.** `Codable` models, an API stub for every RPC, `AppError`; contract test that decodes every seed table and RPC result.
- [x] **P0.8 Design tokens + fonts.** Colors (paper, card, ink, ink-soft, hairline, rose, teal, plum, gold, gold-ink `#86601F`, muted-mark `#948D9E`, tints), type scale with Dynamic Type, 8 pt spacing, radii; palette keys map to `palette_colors`.
- [x] **P0.9 Core components** with `#Preview`s and snapshot tests: Button (fills in my color), Badge, IdeaCard (creator color top bar), StarRating (display + 44 pt input), SeamRing, PartnerRatings, EmptyState, ErrorState, sheet header. A debug-only catalog screen shows them all.
- [ ] **P0.10 Apple + Supabase sign-in config.** App ID, Services ID, Sign in with Apple key, App Group ID; Apple provider on both Supabase projects; steps in `docs/apple-signin.md`.
- [x] **P0.11 Test harness.** `seed.sql` (paired couple with history, solo user, phone-only couple, stranger, admin), debug test sign-in, Maestro installed, `maestro/partner` script, GitHub Actions running pgTAP + Swift tests on every PR.

**Done when:** a debug build opens the catalog against local Supabase and CI is green.

### Phase 1 — Auth, onboarding, account

- [ ] **P1.1 Sign in with Apple** with nonce; session persists in the Keychain across relaunch; Apple's name captured on first sign-in; the authorization code sent to an Edge Function that stores Apple's refresh token in `apple_tokens`.
- [x] **P1.2 `RootView`.** No session → welcome; no profile or `onboarding_step <> 'done'` → onboarding; else tabs. Sign-out and deletion route through it.
- [x] **P1.3 Onboarding.** Name (prefilled) → handle with debounced `handle_available` → color (two cards; `set_my_color`) → pair step with three exits: send request, add partner on this phone, skip.
- [x] **P1.4 Edit profile.** Name, handle, color, with the swap note when paired.
- [x] **P1.5 Delete account.** Typed confirmation → Edge Function revokes the Apple token (Apple requires this for Sign in with Apple apps) → `delete_my_account()` → local sign-out.
- [x] **P1.6 Sign out** clears stores, image cache and Keychain session.

**Done when:** Maestro flow 1 (sign in → onboarding → tabs) and flow 10 (delete account) pass.

### Phase 2 — Solo loop (Plan → lived → reflect)

- [x] **P2.1 Tab shell.** `TabView` with Discover, Plan, Review, Memories, Us; tint = my color; quiet gold dot on Review from the `pending_reviews` count; Discover placeholder.
- [x] **P2.2 Place search.** `MKLocalSearchCompleter` with debounce → `MKLocalSearch` for name, address, coordinates.
- [x] **P2.3 New / edit idea sheet.** Title, description, category, place, optional date; saves solo or to my couple automatically.
- [x] **P2.4 Plan list.** Upcoming (scheduled first, then newest) and Lived groups; IdeaCard; pull-to-refresh; empty state.
- [x] **P2.5 Idea detail.** Planned: **We did this** (`complete_idea`, optional "when was this?") and **Add to Calendar** (EventKit write-only). Completed: review status. Edit/delete rules.
- [x] **P2.6 Photo pipeline.** `PhotosPicker` up to 6 → ImageIO downsample + re-encode off the main actor → upload to `<author>/<review>/<uuid>.jpg` → insert `review_photos`; per-photo retry; a failed upload never leaves a half-saved review.
- [x] **P2.7 Review composer.** Stars (required), text, photos; saves review then photos; haptic on save.
- [x] **P2.8 Review tab.** List from `pending_reviews`; dot clears without relaunch.
- [x] **P2.9 Memories timeline.** Month groups, photos via signed URLs + Nuke, my rating; paging.
- [x] **P2.10 Memory detail + photo viewer.** Hero pager, reflections, photo grid, full-screen pinch-zoom.
- [x] **P2.11 Loading and error pattern.** Shared skeleton, calm error with retry, `Loadable` everywhere.

**Done when:** Maestro flow 2 (plan → we did this → review with photo → Memories) passes, and airplane mode shows designed errors, never a stuck spinner.

### Phase 3 — Pairing and partner on this phone

- [x] **P3.1 Search + send request** (`search_profiles`, `send_pair_request`); outgoing pending card with cancel.
- [x] **P3.2 Incoming request** on Us: accept / decline; color-clash screen when both have the same color (`respond_pair_request(…, keep_my_color)`).
- [x] **P3.3 Paired app state.** `SessionStore` loads couple + partner; queries widen to the couple; SeamRing on Us.
- [x] **P3.4 Share past ideas** checklist after accept, nothing pre-ticked, reachable later from Us (`share_idea_with_partner`).
- [x] **P3.5 Add partner on this phone** (`add_offline_partner`); Us shows "Morgan is on this phone"; edit or remove Morgan.
- [x] **P3.6 Hand-off review.** After my review saves, "Morgan's turn?" sheet → composer in Morgan's color writing `author_id = Morgan`; "written on Riley's phone" label wherever shown.
- [x] **P3.7 Claim.** "Find Morgan on Love Log" sends the request with `claims_placeholder`; Morgan's accept screen explains the sync.
- [x] **P3.8 Relationship dates** + derived stage on Us.
- [x] **P3.9 Unpair, Archive, re-pair.** `end_couple`; shared history is hidden, readable only through Us → Past relationships (#20); re-pair reopens it.

**Done when:** Maestro flows 3 (pairing + color clash), 4 (share past ideas), 5 (phone-only partner + claim) and 7 (unpair, archive, re-pair) pass, with the partner played by `maestro/partner`.

### Phase 4 — Shared couple behavior

- [x] **P4.1 Either partner completes;** both get the review dot.
- [x] **P4.2 Partner review gating.** "Sam reviewed · you'll see it after you add yours"; revealed after saving.
- [x] **P4.3 Per-partner ratings** on Memories cards and detail, never averaged.
- [x] **P4.4 Creator colors and attribution** on Plan cards; a color swap repaints after refresh.

**Done when:** Maestro flow 6 (review gating) passes for all four reviewed / not-reviewed combinations.

### Phase 5 — Community

- [x] **P5.1 Publish.** From memory detail: photo picker over both reviews (mine pre-selected, partner's opt-in) → `publish_idea`; refused states shown kindly (suspended, removed).
- [x] **P5.2 Community section** at the bottom of memory detail (`community_stats`) + Unpublish.
- [x] **P5.3 Discover feed.** `discover_ideas`, newest by default, category chips, paging.
- [x] **P5.4 Nearest + map.** Ask location only here; MapKit `Map` with `Marker`s; "Search this area" re-queries with a radius.
- [x] **P5.5 Community idea detail** + **Add to my plans** (`add_to_my_plans`) + `record_idea_view` on open.
- [x] **P5.6 Report + block.** ··· menu everywhere a community idea appears; report sheet with reasons and "also block"; `block_idea_owners`; blocked content disappears at once.
- [x] **P5.7 Support contact** in Us → About (App Review wants a visible contact for user-generated content).

**Done when:** Maestro flows 8 (publish → stranger saves it) and 9 (report, block, third report hides it) pass.

### Phase 6 — Admin site and cleanup jobs

See **Admin site** below; also deploy `purge-photos`, the Vault secrets and the schedule migration to dev, and the Apple-token Edge Functions from Phase 1.

**Done when:** you can clear a report queue end to end and the purge backlog reads zero after an hour.

### Phase 7 — Widgets and Siri (ships in 1.0)

- [ ] **P7.1 App Group snapshot.** After each refresh the app writes a small JSON file (next planned date, recent memories with one cached photo each) to the App Group, then reloads widget timelines; widgets and Siri answers read it without touching Supabase.
- [ ] **P7.2 "Next date" widget** (small, medium): title, day and place of the next scheduled idea, or "Nothing planned" opening Plan. No countdowns or nudges.
- [ ] **P7.3 "On this day" widget** (medium, large): a memory from a year ago with its photo and both ratings, falling back to a random memory; current couple or solo only, never a past couple's (#20).
- [ ] **P7.4 "Add a date idea"** App Intent; Siri asks for a title if missing; saves to my couple or solo list.
- [ ] **P7.5 "We did it"** App Intent; planned ideas exposed as App Entities so Siri asks which; runs `complete_idea`, leaving the review for the app.
- [ ] **P7.6 "What's our next date?"** answered from the snapshot.
- [ ] **P7.7 Spotlight** indexes ideas and memories as entities so they open from search.
- [ ] **P7.8 Tests.** AppIntentsTesting for all three intents; snapshot tests for every widget size.

**Done when:** widgets update after a refresh and all three Siri phrases work with the app closed.

### Phase 8 — Hardening

- [x] **P8.1 Empty states** on every screen.
- [x] **P8.2 Offline pass:** double-submit guards, rollback on failure, retry on every mutation.
- [ ] **P8.3 Accessibility:** Dynamic Type to XL, VoiceOver labels (seam ring, stars, review dot, widgets), 44 pt targets, contrast.
- [ ] **P8.4 Performance:** Instruments pass on Memories and Discover scrolling; cold start under 1.5 s on an iPhone 12.
- [ ] **P8.5 Icon, launch screen, app name** (trademark check from the outline still open).
- [x] **P8.6 MetricKit** hang and crash reports wired to a simple log.

**Done when:** all 10 Maestro flows pass nightly for a week and the device checklist is clean.

### Phase 9 — Release

Production cutover, TestFlight beta and App Review, as laid out in **Release** below.

### Phase 10 — Apple Intelligence (after launch)

Every feature here is optional and hidden when `SystemLanguageModel` reports it unavailable (phones without Apple Intelligence, or with it turned off).

- [ ] **P10.1 Flyer to idea.** Photograph a flyer, ticket or menu; Vision reads the text and Foundation Models returns a `@Generable` draft (title, place, date) that opens the normal New idea sheet.
- [ ] **P10.2 Suggested category** when saving an idea; the person always confirms.
- [ ] **P10.3 Memory caption.** After both partners have reviewed, an optional one-line summary of the two reflections.
- [ ] **P10.4 Ideas for you.** Suggestions from your own past ratings, computed on the phone; nothing about your reviews is sent anywhere.
- [ ] **P10.5 Evaluations** for each prompt, so model updates don't silently change behavior.

**Done when:** each feature works on an Apple Intelligence phone and disappears cleanly on one without it.

## Admin site

A small Next.js app in `admin/` that signs you in with Supabase Auth and calls the `admin_*` RPCs, so no service-role key ever reaches a browser. Build it in Phase 6, before community goes to TestFlight.

| Page | What it does | Backed by |
| --- | --- | --- |
| Sign in | Magic link or Apple; anyone not in `admins` sees "not authorized" | Supabase Auth + `is_admin()` |
| Report queue | One row per idea, auto-hidden first: count, reasons, notes, first/last report | `admin_report_queue()` |
| Idea review | Title, description, place, shared photos, who shared it, report history | ideas + `review_photos` admin RLS, signed URLs |
| Actions | Restore (back in community, reports dismissed) or Remove (unpublished, can't be re-published), with a note | `admin_moderate_idea()` |
| People | Look up by handle; suspend or unsuspend with a note | `admin_set_suspended()` |
| Log | Every manual and automatic action, newest first | `moderation_actions` |
| Health | Purge backlog (queued, stuck after 5 tries, oldest) | `admin_purge_backlog()` |

- [ ] **A.1** Scaffold Next.js (App Router) in `admin/`, `@supabase/ssr` cookie session, its own generated `db.types.ts`.
- [ ] **A.2** Add yourself to `admins` on dev and prod via the SQL editor.
- [ ] **A.3** Build the seven pages above; no write path that isn't an RPC.
- [ ] **A.4** Deploy to Vercel behind your own domain; disable search indexing.
- [ ] **A.5** Keep `docs/moderation.md` current: check the queue daily during beta, within 24 hours after launch; what counts as Remove vs Restore; when to suspend.

## Testing

The database carries the product rules, so pgTAP carries the most weight; Maestro proves the ten flows a real couple would walk through.

| Layer | Tool | What it covers | Runs |
| --- | --- | --- | --- |
| Database | pgTAP via `supabase test db` | Every RPC and policy: pairing, claim, colors, archive, review gating, publish, moderation, deletion, storage paths | Every PR, from a fresh `db reset` |
| Edge Functions | Deno tests against local Supabase | `purge-photos`, Apple token store and revoke | PRs touching `supabase/functions` |
| Model contract | Swift Testing | Every table and RPC result in the seed decodes into the Swift models | Every PR |
| App logic | Swift Testing | Image downsampling, stores' `Loadable` transitions, invalidation, review-dot count, snapshot writer | Every PR |
| Screens and widgets | `swift-snapshot-testing` | Core components, key screens, every widget size, default and XL text | Every PR |
| Siri | AppIntentsTesting | The three intents and their entity queries | Every PR |
| Flows | Maestro on the iOS simulator | The ten flows below | Flows 1–2 on every PR; all ten nightly and before each TestFlight build |
| Devices | Manual checklist | iPhone SE-size screen, a current phone on iOS 27, one on iOS 26, VoiceOver, Dynamic Type XL, airplane mode | End of each phase |

**Maestro flows**

1. Test sign-in → onboarding → tabs.
2. Plan an idea → We did this → review with a photo → it appears in Memories.
3. Pairing request accepted by the scripted partner, with a color clash.
4. Share past ideas after pairing.
5. Partner on this phone: hand-off review, then the partner claims the profile via script.
6. Review gating: partner's review hidden until mine is saved.
7. Unpair → history hidden, read-only under Us → Past relationships → re-pair reopens it.
8. Publish → appears in Discover for a stranger → stranger adds it to their plans.
9. Report and block; the third report hides it.
10. Delete account; the partner's history stays.

**How the hard parts are handled**

- [ ] **T.1 Sign in with Apple can't be automated.** A launch argument (`-uiTestUser jordan`) signs in a seeded account with email and password against local Supabase; `#if DEBUG` only, and CI checks the release build doesn't contain it.
- [ ] **T.2 Known data.** `supabase db reset` with `seed.sql` before every suite.
- [ ] **T.3 Two people.** One simulator; `maestro/partner` plays the other person through the API (send request, accept, review, report).
- [ ] **T.4 Photos and location.** `xcrun simctl addmedia` preloads the photo library; `xcrun simctl location set` fixes the location for Discover.
- [ ] **T.5 CI.** GitHub Actions macOS runner: pgTAP, Swift tests, snapshot tests and Maestro flows 1–2 on every PR; all flows nightly.
- [ ] **T.6 Rule:** a new policy or RPC lands with its pgTAP test in the same PR; a new screen lands with its identifiers and, if it's in a flow, the flow update.

## Release

Ship community in the first App Store build only if report, block, the admin queue and a support contact all work in that build; otherwise hide Discover and Publish behind a flag and ship the couple loop first.

**Production cutover**

- [ ] **R.1** `supabase db push` to prod after you've read every migration; run the pgTAP suite against a prod branch once.
- [ ] **R.2** Prod Apple provider, `review-photos` bucket, Vault secrets, `purge-photos` and Apple-token functions deployed, purge cron running, daily backups on.
- [ ] **R.3** Release scheme reads `Prod.xcconfig`; a CI check greps the archive for the dev URL and the debug sign-in.
- [ ] **R.4** Xcode Cloud workflow: archive on `main` tags, upload to TestFlight.

**Beta**

- [ ] **R.5** Internal TestFlight, then 3–5 real couples, at least 2 solo users and 1 phone-only couple, for at least two weeks.
- [ ] **R.6** One-page "what to try" script: plan → we did this → both review → publish; pair and unpair; phone-only hand-off; widgets; the three Siri phrases; report something.
- [ ] **R.7** Triage feedback into fix tasks before submission.

**App Review checklist**

| Requirement | Where it's met |
| --- | --- |
| 4.8 Sign in with Apple | It's the only login, which is allowed |
| Sign in with Apple token revocation | Account deletion revokes the user's Apple token through an Edge Function |
| 5.1.1(v) account deletion in app | Us → Account → Delete account, within 3 taps |
| 1.2 user-generated content | Report, block, auto-hide, admin removal, published support email |
| Privacy nutrition labels | Name, photos, other user content; coarse location for Discover, not linked to identity; no third-party tracking or crash SDK |
| Privacy policy | Hosted page: photos stripped of EXIF/GPS, reviews kept for a partner after deletion, community sharing is opt-in and reversible, AI features run on device |
| Demo access | Notes explaining Sign in with Apple plus seeded demo couple steps; screenshots of report, block and the admin queue |
| Fixes after launch | Normal App Review updates; request expedited review for a serious bug |

**Listing:** name (trademark check still open), subtitle, description leading with "works solo or together", 6–8 screenshots from seed data including a widget, Lifestyle category, age rating questionnaire answered for user-generated content.

## Building with Claude Code

Claude Code can write nearly all of this, but it can't hold an Apple account, test on your phone or answer App Review, so those steps stay yours and set the real pace. In Swift, Claude is weakest on the newest iOS 26/27 APIs, so the setup below gives it build errors, previews and screenshots to check itself against.

**Set up once (Phase 0)**

- [ ] **C.1 `CLAUDE.md` at the repo root:** product rules, architecture rules, commands, and the never-do list.
- [ ] **C.2 Docs in the repo:** this plan, `data-model.md`, the outline and `design/`.
- [ ] **C.3 Xcode's agent tools:** turn on external agents in Xcode → Settings → Intelligence. then `claude mcp add --transport stdio xcode -- xcrun mcpbridge` (Xcode 26.3+) for builds, diagnostics and SwiftUI previews; export Xcode's agent skills with `xcrun agent skills export`.
- [ ] **C.4 XcodeBuildMCP** (`claude mcp add XcodeBuildMCP -- npx -y xcodebuildmcp@latest mcp`) so Claude can run the simulator, take screenshots and read test results as structured data ([repo](https://github.com/getsentry/XcodeBuildMCP)).
- [ ] **C.5 Supabase:** agent skills (`npx skills add supabase/agent-skills`) and the Supabase MCP on the dev project only, read-only; migrations reach prod only through `supabase db push` after you've read them.
- [ ] **C.6 Mockups in the repo:** PNGs in `docs/design/screens/`, markup in `docs/design/src/`, index in `docs/design/README.md`. Re-export them whenever the mockups change.

**How to run each task**

- One task ID per session and per pull request (`/task P2.6`), starting in plan mode so you approve the approach first.
- For any iOS 26/27 API, Claude checks Apple's current docs through the Xcode tools before writing code, instead of trusting memory.
- Database first: Claude writes the pgTAP test, watches it fail, then the migration.
- Claude builds, runs the tests and screenshots the changed screen before calling a task done; you look at the screenshot.
- You read every migration, RLS policy and RPC diff yourself. That's where a plausible mistake leaks someone's memories, so it's the one review you never skip.

**Steps only you can do**

| Step | When |
| --- | --- |
| Apple Developer account, App ID, Sign in with Apple key, App Group, signing | Phase 0 |
| Supabase prod project, Vault secrets, Apple key in Edge Function secrets | Phase 0 and Phase 9 |
| Testing on real iPhones (VoiceOver, Dynamic Type, airplane mode, widgets, Siri) | End of every phase |
| Recruiting beta couples and reading their feedback | Phase 9 |
| App Store Connect listing, privacy labels, answering App Review | Phase 9 |
| Design calls when a screen doesn't feel right | Throughout |

## Timeline and risks

With Claude Code writing the code, expect about 10–11 part-time weeks to the App Store, widgets and Siri included, with a TestFlight-able build after Phases 2, 4 and 6. Coding shrinks most; the beta with real couples, device testing and App Review don't, so Phase 9 is the longest bar.

| Phase | Weeks (part-time, estimate) | Gate after it |
| --- | --- | --- |
| 0 Foundations | 0.5 | |
| 1 Auth + onboarding | 0.5 | |
| 2 Solo loop | 1.5 | Solo beta |
| 3 Pairing + phone-only | 1 | |
| 4 Shared behavior | 0.5 | Couple beta |
| 5 Community | 1 | |
| 6 Admin + cleanup | 0.5 | Community beta |
| 7 Widgets + Siri | 1 | |
| 8 Hardening | 1 | |
| 9 Beta + App Review | 3 | In the App Store |

If time runs short, cut at the Couple beta gate: Phases 5 and 6 come out together and the app still ships complete for couples.

| Risk | Fallback |
| --- | --- |
| Claude uses outdated or invented iOS 26/27 APIs | Xcode agent tools for current docs and builds; snapshot and AppIntentsTesting tests; you check screenshots |
| Swift 6 concurrency errors send Claude in circles | Keep stores `@MainActor`, API calls `async`; if a task loops twice, stop and narrow it |
| Offline-partner claim merges the wrong rows | pgTAP cases for every claim path; run it on a Supabase branch with seed data before beta |
| Swift models drift from the schema | Contract test decodes seed data on every PR |
| App Review objects to keeping a deleted user's reviews for their partner | One-line change in `delete_my_account` to delete them too |
| App Review flags community moderation | Ship with Discover and Publish behind a flag; the couple loop stands alone |
| Free Supabase projects pause when idle | Move prod to a paid plan before beta |
| Part-time capacity slips | Every phase ends shippable; Phase 8 polish can trim before Phase 9 |

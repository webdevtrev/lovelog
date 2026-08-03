# Love Log — Full Ticket Backlog (MVP)

Tickets are ordered for execution. Each ticket lists its dependencies; anything without a listed dependency depends only on the tickets before it in the same phase. IDs are stable — reference them in commits (`LL-014: add design tokens`).

**Conventions used throughout:**
- "RLS" = Row-Level Security policy in Postgres.
- All schema changes are Supabase migrations committed to the repo (`supabase/migrations/`), never dashboard edits.
- "AC" = acceptance criteria. A ticket is not done until every AC passes.

---

## Phase 0 — Foundations (backend + project scaffolding)

### LL-001 · Create Supabase project & environments ✅ DONE
> **Status:** Done, with one deliberate deviation — decision was **single project for now**: the existing `vwdgxmmhfisefsbvepig` project serves as **dev**; `love-log-prod` and its daily backups are **deferred to LL-066** (tracked in `docs/environments.md`). CLI installed, `supabase init` run, `supabase/migrations/` created, root `.gitignore` + `Config.example.xcconfig` added, env config documented. Remaining manual step: `supabase login` + `supabase link` (interactive) before `supabase db push` works from a fresh clone.

**Instructions:**
- Create two Supabase projects: `love-log-dev` and `love-log-prod`. Do all work against dev; prod receives only reviewed migrations.
- Install the Supabase CLI locally; run `supabase init` in the repo and link the dev project (`supabase link`).
- Store project URLs and anon keys in an untracked config (see LL-013 for iOS-side handling).
- Enable database backups on prod (daily).

**AC:**
- `supabase db push` works against dev from a fresh clone.
- Prod project exists but has no schema yet.

---

### LL-002 · Migration: `users` profile table + auto-create trigger
**Instructions:**
- Create `public.users`:
  - `id uuid primary key references auth.users(id) on delete cascade`
  - `name text`
  - `handle text unique` — add `check (handle ~ '^[a-z0-9_]{3,20}$')`; store lowercase
  - `color text not null default 'rose'` — constrain to the app's palette enum values, not free hex
  - `onboarding_status text not null default 'incomplete'` — enum-check: `incomplete / complete`
  - `archived boolean not null default false`
  - `created_at timestamptz not null default now()`
- Add a `security definer` trigger on `auth.users` insert that creates the matching `public.users` row (standard Supabase pattern), leaving `name`/`handle` null until onboarding.
- Add a case-insensitive unique index on `handle`.

**AC:**
- Creating an auth user (via dashboard test) produces a profile row automatically.
- Duplicate handle insert fails regardless of case.

---

### LL-003 · Migration: `couples` table + integrity constraints
**Instructions:**
- Create `public.couples`:
  - `id uuid primary key default gen_random_uuid()`
  - `inviter_id uuid not null references public.users(id)`
  - `invited_id uuid not null references public.users(id)`
  - `status text not null default 'pending'` — check: `pending / accepted / declined / cancelled / ended`
  - `dating_since date`, `engaged_on date`, `married_on date`
  - `created_at`, `accepted_at`, `ended_at` timestamps
  - `check (inviter_id <> invited_id)`
- **Partial unique indexes (the critical part):**
  - A user may be in at most one `accepted` couple: create a partial unique index on `least(inviter_id, invited_id), greatest(inviter_id, invited_id)` where `status = 'accepted'` — *and* enforce per-user via two partial indexes (`inviter_id where status='accepted'`, `invited_id where status='accepted'`) so a user can't be in two different accepted couples.
  - At most one `pending` request between any unordered pair: partial unique index on `(least(...), greatest(...)) where status = 'pending'`. This makes crossed invites impossible at the DB level; LL-041 handles it in UX.
- Do **not** store relationship stage; it is derived (married > engaged > dating).

**AC:**
- Inserting a second accepted couple for the same user fails.
- Inserting B→A pending while A→B pending exists fails.
- A user with an `ended` couple can create a new `pending`/`accepted` couple.

---

### LL-004 · Migration: `ideas` table
**Instructions:**
- Create `public.ideas`:
  - `id uuid primary key default gen_random_uuid()`
  - `creator_id uuid not null references public.users(id)`
  - `couple_id uuid references public.couples(id)` — **nullable** (solo)
  - `title text not null check (char_length(title) between 1 and 120)`
  - `description text`
  - `location_lat double precision`, `location_lng double precision`, `location_address text` (all nullable, but check that lat/lng are set together)
  - `status text not null default 'idea'` — check: `idea / completed`
  - `scheduled_at timestamptz` (informational only)
  - `completed_at timestamptz` — check: `(status = 'completed') = (completed_at is not null)`
  - `visibility text not null default 'shared'` — check: `private / shared` (partner-level; no MVP UI, but RLS must honor it — LL-009)
  - `shared_at timestamptz` (community-level; null = not shared)
  - `shared_photo_ids uuid[] not null default '{}'`
  - `origin_idea_id uuid references public.ideas(id)` (provenance; unused in MVP)
  - `created_at timestamptz not null default now()`

**AC:**
- Cannot set `status='completed'` without `completed_at` (and vice versa).
- Solo idea (null `couple_id`) inserts cleanly.

---

### LL-005 · Migration: `reviews` table
**Instructions:**
- Create `public.reviews` (plural; avoid clashing with SQL keywords):
  - `id uuid primary key default gen_random_uuid()`
  - `idea_id uuid not null references public.ideas(id) on delete cascade`
  - `user_id uuid not null references public.users(id)`
  - `rating smallint not null check (rating between 1 and 5)`
  - `photos jsonb not null default '[]'` — array of `{id: uuid, path: text}` objects so `shared_photo_ids` can reference individual photos stably
  - `text text`
  - `created_at timestamptz not null default now()`
- **`unique (idea_id, user_id)`** — one review per partner per idea. This constraint is what makes "needs review" computable.

**AC:**
- Second review by same user on same idea fails.
- Deleting an idea cascades its reviews.

---

### LL-006 · Migration: public `shared_ideas` view
**Instructions:**
- RLS is row-level, not column-level — never expose the base `ideas` table publicly. Create a view exposing **only**: `id`, `title`, `description`, `location_lat/lng/address`, `shared_at`, `shared_photo_ids`, plus a computed `avg_rating` and `rating_count` (join `reviews` on `idea_id`, restricted to ideas where `shared_at is not null`).
- Create it as `security invoker = false` is dangerous here — instead make it a `security definer` **function** returning the row set, or a view owned by a role with a narrow grant; whichever you choose, verify an anonymous/other-couple user can read *only* the listed columns and *only* shared rows.
- Explicitly exclude: `creator_id`, `couple_id`, `scheduled_at`, `visibility`, `status`, `completed_at`. Community identity is anonymous in MVP.

**AC:**
- Signed-in user from a different couple can select shared rows and sees only the whitelisted columns.
- Un-shared ideas never appear, even by direct `id` lookup.

---

### LL-007 · RLS: `users`
**Instructions:**
- Enable RLS.
- `select`: own row, always. Partner's row when an `accepted` (or `ended` — decide and document; recommended: accepted only for profile edits, accepted-or-ended for read so history renders names) couple links them. Any user's `handle` + `name` + `color` must be searchable for pairing — implement partner search via a `security definer` RPC (`search_users(handle_query)`) that returns only `id, handle, name, color`, rather than opening `select` on the whole table.
- `update`: own row only; disallow changing `id`.
- No client `insert`/`delete` (trigger inserts; deletion via LL-022 function).

**AC:**
- User A cannot `select *` on user C (stranger).
- RPC search returns strangers' minimal fields only.

---

### LL-008 · RLS: `couples`
**Instructions:**
- Enable RLS.
- `select`: rows where `auth.uid() in (inviter_id, invited_id)`, any status.
- `insert`: only as `inviter_id = auth.uid()`, status forced to `pending`; block inserting if inviter already has an accepted couple (constraint from LL-003 backstops this).
- `update`: invited user may set `pending → accepted/declined`; inviter may set `pending → cancelled`; either partner may set `accepted → ended` and edit the three date fields while `accepted`. Enforce legal transitions with a trigger or `with check` clauses — clients must not be able to jump `declined → accepted`.
- No `delete` — history is preserved.

**AC:**
- Invited user can accept; a third user cannot touch the row.
- `ended` couple rows remain readable by both ex-partners.

---

### LL-009 · RLS: `ideas` (including `visibility` and `ended` behavior)
**Instructions:**
- Enable RLS. Decide and encode the two policy questions now:
  1. **`visibility = 'private'`**: readable only by `creator_id`, even within an accepted couple. Honor this from day one so the future "surprise date" feature isn't built on policies that never worked.
  2. **`ended` couples**: partners retain `select` on ideas whose `couple_id` points to a couple they were in with status `accepted` **or** `ended` (history preserved), but `update` requires the couple to be currently `accepted`.
- `select`: creator always; partner when couple is accepted/ended and `visibility='shared'`.
- `insert`: `creator_id = auth.uid()`; if `couple_id` set, it must be the creator's accepted couple.
- `update`: creator can edit everything; partner (accepted couple, shared visibility) can set `status/completed_at` (either partner completes) — restrict which columns the partner may change via trigger or a dedicated `complete_idea` RPC (recommended: RPC, simpler to reason about).
- `delete`: creator only, and only while `status='idea'` (deleting completed history destroys the partner's memories — block it; offer archived/hidden later if needed).

**AC (write as SQL tests in LL-016):**
- Partner can complete but cannot retitle.
- Partner cannot see `private` idea.
- Ex-partner can still read shared completed ideas, cannot edit.
- Stranger sees nothing.

---

### LL-010 · RLS: `reviews`
**Instructions:**
- Enable RLS.
- `select`: own reviews always; partner's reviews when the idea's couple links you (accepted or ended — memories persist).
- `insert`: `user_id = auth.uid()`, idea must be `completed`, and user must be creator or partner on that idea.
- `update/delete`: own review only. Decide: allow edits indefinitely (recommended for MVP — it's a journal, not a marketplace).

**AC:**
- User cannot review an idea still in `idea` status.
- User cannot insert a review as their partner.

---

### LL-011 · Storage buckets + policies
**Instructions:**
- Bucket `review-photos` (private): path convention `review-photos/{user_id}/{review_id}/{photo_id}.jpg`. Policies: user writes only under their own `user_id` prefix; reads allowed for self and for partner (mirror LL-010 select logic — Storage policies can join against tables).
- Bucket `shared-photos` (public read): populated only by the share flow (LL-052), which **copies** selected photos here at share time under `shared-photos/{idea_id}/{photo_id}.jpg`. Copy-on-share keeps the private bucket sealed and makes un-share (LL-059) a simple delete.
- Set max upload size (e.g., 5 MB) on both buckets as a backstop to client compression.

**AC:**
- Partner can render each other's review photos; stranger gets 403 on `review-photos`.
- Anyone can fetch a `shared-photos` object by URL.

---

### LL-012 · Sign in with Apple configuration (Apple + Supabase)
**Instructions:**
- Apple Developer portal: create App ID with SIWA capability, a Services ID, and a SIWA key (.p8). 
- Supabase Auth: enable Apple provider with the Services ID, team ID, key ID, and key. Configure both dev and prod projects.
- Enable native flow (the iOS app will use `ASAuthorizationController` + `signInWithIdToken`, not a web redirect).
- Document every portal step in `docs/apple-signin.md` — you will need it again for prod and for any credential rotation.

**AC:**
- A test token exchange against dev succeeds (verifiable once LL-018 exists; for now, config validated via Supabase dashboard test).

---

### LL-013 · Xcode project setup
**Instructions:**
- Create the Xcode project: iOS 26 minimum (the tab bar design assumes Liquid Glass), SwiftUI lifecycle, single app target.
- Add `supabase-swift` via SPM.
- Config handling: `Config.xcconfig` per environment (dev/prod) supplying Supabase URL + anon key into Info.plist; xcconfig files gitignored, `Config.example.xcconfig` committed.
- Set up folder structure: `App/`, `DesignSystem/`, `Features/{Auth,Onboarding,Plan,Review,Discover,Us,Pairing}/`, `Data/` (models, repositories), `Support/`.
- Register bundle fonts: Fraunces (variable), Inter, IBM Plex Mono (confirm licenses permit embedding — all three are OFL, fine).

**AC:**
- App builds and shows a placeholder screen against the dev Supabase URL.
- Switching schemes switches environment.

---

### LL-014 · Design tokens in SwiftUI
**Instructions:**
- Translate `love-log-design-system.html` into code, one source of truth:
  - `LLColor`: paper `#EDEAF0`, card `#FBFAFC`, ink `#211D2A`, inkSoft `#5A5564`, hairline `#DBD6E2`, rose `#B15366`, roseTint `#F3E1E3`, teal `#2E6B66`, tealTint `#E1EBE8`, plum `#6B4A6E`, gold `#B4842D`, goldTint `#F4E9D3`. Define the **partner color palette** (the "broader set" users pick from) now — minimum: rose, teal, plum, gold + 2–4 more; each needs a tint. Store palette keys, not hex, in `users.color`.
  - `LLType`: Fraunces 600/34 display, Fraunces 500/22 section, Inter 400/17 body, Inter 600/15 label, Plex Mono 500/12 data — expose as `Font` extensions supporting Dynamic Type via `relativeTo:`.
  - `LLSpacing`: 4/8/12/16/24/32/48. `LLRadius`: card 20, control 14, full round.
- Dark mode: out of MVP scope — lock the app to light appearance explicitly rather than shipping accidental half-dark UI.

**AC:**
- A `DesignSystemPreview` screen renders all tokens (used for visual QA throughout the project).

---

### LL-015 · Core reusable components
**Instructions:** Build in isolation with SwiftUI previews, matching the design system HTML:
- `LLButton` — primary (rose fill), secondary (hairline outline), text styles.
- `LLBadge` — mono 11pt, pill; variants: planned (teal tint), needs-review (gold tint), done (rose tint).
- `IdeaCard` — card surface, 3px top bar in **creator's** color (solid, never blended), Fraunces title, meta line, optional badge + stars.
- `StarRating` — display + interactive input modes, gold fill, hairline empty; 44pt touch targets in input mode.
- `AvatarRing` — **the seam**: paired variant renders a conic gradient blending partnerA color → plum → partnerB color with soft transitions (port the CSS conic stops); solo variant is a single-color ring. Initials in Fraunces inside.
- `EmptyState` — dashed border, Fraunces headline, body, primary button slot.

**AC:**
- Preview catalog shows every component/variant; visually matched against the HTML side-by-side.

---

### LL-016 · RLS + constraint test suite
**Instructions:**
- Add SQL tests (pgTAP, or plain scripts run via `supabase db test` / psql in CI) with at least four seeded users: A+B (accepted couple), C (solo), D (stranger), plus an ended couple A+E fixture.
- Cover every AC listed in LL-002 through LL-011. This suite is the contract for all later phases — any new policy gets a test here first.

**AC:**
- One command runs the whole suite green from a fresh `supabase db reset`.

---

### LL-017 · Data layer: models + repositories
**Instructions:**
- Swift `Codable` models mirroring tables: `UserProfile`, `Couple`, `Idea`, `Review` (+ enums for statuses, visibility, palette color).
- Repository protocol per aggregate (`IdeaRepository`, `CoupleRepository`, …) with a Supabase implementation; all async/throwing; errors mapped to a small `LLError` enum (network, unauthorized, conflict, unknown) that UI can render.
- `SessionStore` observable: current auth session + current `UserProfile` + current accepted `Couple?` (single source of truth the whole app watches).

**AC:**
- Unit-testable: repositories accept an injected client; a mock conformance exists for previews/tests.

---

## Phase 1 — Auth, profile, onboarding

### LL-018 · Sign in with Apple flow + session management
**Instructions:**
- Implement native SIWA: `SignInWithAppleButton` → `ASAuthorization` credential → `supabase.auth.signInWithIdToken(provider: .apple, idToken:, nonce:)` with a proper random nonce (raw + SHA256 pattern).
- Capture the Apple-provided full name on **first** sign-in only (Apple never sends it again) and stash it as the default for onboarding's name field.
- Session persistence: rely on supabase-swift keychain storage + auto refresh; on launch, restore session before rendering.

**AC:**
- Fresh install → sign in → relaunch app → still signed in without re-auth.
- Revoking the app in Apple ID settings and signing in again still works (new user path not duplicated — same `auth.users` row).

---

### LL-019 · Root router
**Instructions:**
- Single `RootView` switching on `SessionStore`: no session → welcome/sign-in; session + `onboarding_status = incomplete` → onboarding; else → main tab bar.
- No screen below the router assumes auth state; deep transitions (sign-out, account deletion) route through here.

**AC:**
- Killing the app in any state relaunches into the correct screen.

---

### LL-020 · Onboarding flow
**Instructions:**
- Steps: (1) welcome — one screen stating the philosophy, no carousel; (2) name (pre-filled from Apple if available); (3) handle — live availability check via debounced RPC, inline validation matching the DB regex; (4) color — pick from the partner palette, live-previewed on a solo `AvatarRing`; (5) done → set `onboarding_status = complete`.
- Copy tone per design principles: no pressure to pair; pairing is *not* part of onboarding (it lives in the Us tab).

**AC:**
- Taken handle shows inline error before submit.
- Completing onboarding lands on the Plan tab; relaunch does not re-show onboarding.

---

### LL-021 · Profile edit
**Instructions:**
- From Us tab: edit name, handle (same validation), color. Changing color updates rings and card bars everywhere on next render (colors are read from profile, never cached in ideas).

**AC:**
- Handle collision on save surfaces the conflict error gracefully.

---

### LL-022 · Account deletion
**Instructions:**
- Required by App Review for any app with account creation. Implement a `security definer` RPC or Edge Function `delete_account()`:
  - Deletes the user's storage objects under their `review-photos/{user_id}/` prefix.
  - Deletes their reviews; nulls-out or reassigns nothing else — their solo ideas delete (cascade decision: delete solo ideas; **keep** shared-couple ideas but anonymize `creator_id` handling is complex — MVP decision: couple ideas remain, creator's profile row is deleted, UI must render "former partner" for missing profiles).
  - Sets any accepted couple to `ended`.
  - Deletes `auth.users` row (cascades `public.users`).
- Confirm with a typed confirmation UI ("Delete my account"), then sign out locally and route to welcome.

**AC:**
- Post-deletion, partner's app still renders shared history without crashing (missing-profile fallback).
- Deleted user's photos are gone from storage.

---

### LL-023 · Sign out
**Instructions:** Us tab action; clears session + local caches, routes to welcome.

**AC:** No stale user data visible after signing into a different account on the same device.

---

## Phase 2 — The solo loop (Plan → Experience → Reflect)

### LL-024 · Main tab bar shell
**Instructions:**
- Four tabs: Plan, Review, Discover (placeholder view until Phase 5), Us — native iOS 26 tab bar so Liquid Glass comes for free; match the design's floating pill look, don't hand-roll glass.
- Review tab supports a **quiet gold dot** badge (custom, not the red system badge — design principle: no alarm numbers). Badge state driven by a published `needsReviewCount` (LL-031).

**AC:** Dot appears/disappears reactively; VoiceOver announces "Review, needs attention".

---

### LL-025 · Create idea form
**Instructions:**
- Sheet from Plan tab "+": title (required), description, location (LL-026), optional scheduled date (date+time, clearable).
- Saves with `couple_id = SessionStore.couple?.id` (null for solo — same form, zero solo-specific UI).
- Optimistic dismiss with rollback on failure.

**AC:** Solo user and paired user create ideas through the identical flow; row lands with correct `couple_id`.

---

### LL-026 · Location picker
**Instructions:**
- `MKLocalSearchCompleter` search field → results list → selection stores lat/lng + formatted address string. Also allow free-text address without coordinates (store address only) and "no location".
- No location permission required for MVP (search doesn't need it); do not request location permission at all.

**AC:** Idea saves with (a) full location, (b) address-only, (c) none.

---

### LL-027 · Plan tab list
**Instructions:**
- Fetch ideas where `status = 'idea'` for me (solo + my couple's), sorted: scheduled ones first ascending by `scheduled_at`, then unscheduled by `created_at` desc.
- Render `IdeaCard`s: creator color bar, "planned" badge, meta line ("Sat, Aug 2 · added by Jordan" / "No date set").
- Pull-to-refresh + fetch-on-appear (LL-037 infra).

**AC:** Matches design HTML card treatment; scroll performance fine with 100 seeded ideas.

---

### LL-028 · Idea detail view
**Instructions:**
- Full title/description, location row (opens Apple Maps via `MKMapItem` on tap), scheduled date, creator attribution, primary action "Mark as completed" (LL-030), overflow menu: edit, delete (rules per LL-029), and later share-to-community (LL-052).

**AC:** All idea states render sensibly (no description, no location, no date).

---

### LL-029 · Edit & delete idea
**Instructions:**
- Edit: same form as create, prefilled; creator-only (hide for partner — RLS enforces anyway).
- Delete: creator-only, only while `status='idea'`, destructive confirmation. Completed ideas expose no delete (memory preservation, per LL-009).

**AC:** Partner viewing a shared idea sees complete but not edit/delete.

---

### LL-030 · Mark completed
**Instructions:**
- Via `complete_idea(idea_id)` RPC (from LL-009): sets `status='completed'`, `completed_at=now()`. Offer optional back-dating ("When was this?" defaulting to now) since retroactive/spontaneous completion is a first-class path — allow creating an idea and completing it in one sitting.
- On success: gentle confirmation, idea leaves Plan list, Review badge updates.

**AC:** Completing an idea created 5 minutes ago with a back-dated `completed_at` last week works and orders correctly in the timeline.

---

### LL-031 · Review tab: needs-review list + badge
**Instructions:**
- Query: completed ideas visible to me with **no `reviews` row for (idea_id, auth.uid())** — computed at fetch, never stored.
- Two sections: "Needs your review" (cards with gold badge, per design) and below it the memory timeline entry point (or combine per LL-035 layout).
- Publish `needsReviewCount` for the tab dot.

**AC:** Writing a review removes the item and clears the dot when count hits zero, without app restart.

---

### LL-032 · Photo pipeline: pick + compress
**Instructions:**
- `PhotosPicker` (multi-select, cap at 6 per review). For each: downscale longest edge to 2000px, encode JPEG quality 0.75, strip EXIF/GPS metadata (privacy — do this deliberately), target ≲ 800KB.
- Pure utility with unit tests on fixture images; runs off-main.

**AC:** 48MP photo lands under ~1MB, correct orientation, no GPS tag in output.

---

### LL-033 · Photo upload
**Instructions:**
- Upload each compressed photo to `review-photos/{user_id}/{review_id}/{uuid}.jpg`; build the `photos` jsonb array of `{id, path}`.
- Handle partial failure: retry per-photo; review submit blocked until all resolve or user removes failed items.

**AC:** Airplane-mode mid-upload produces a recoverable state, not a half-written review.

---

### LL-034 · Review composer
**Instructions:**
- From a needs-review card: star input (1–5, required), photo picker (optional), text field (optional, "How was it?" placeholder — keep prompts minimal, reflection prompts are a future feature).
- Submit inserts the `reviews` row (unique constraint = double-tap safe).
- Reviews are per-person and independent — nothing here references the partner's review.

**AC:** Rating-only review submits; full review with 6 photos submits; second submit attempt no-ops gracefully.

---

### LL-035 · Memory timeline
**Instructions:**
- Reverse-chronological completed ideas grouped by month/season with **Fraunces dividers** ("Our first spring" voice — use month-year for MVP: "July 2026" in Fraunces 500/22).
- Each entry: title, completed date (mono), photo grid (`scaledToFill` + clipped, center-weighted crop per design), star display. Solo user sees only their own review; paired display comes in LL-049.
- Paginate (e.g., 20 per page, infinite scroll).

**AC:** Timeline with 60+ completed ideas scrolls smoothly; photos crop centered, never distorted.

---

### LL-036 · Full-screen photo viewer
**Instructions:**
- Tap any timeline/review photo → full-screen pager, uncropped (`scaledToFit`), pinch-zoom, swipe-down dismiss. Always shows the original full image, honoring "full uncropped image always available on tap".

**AC:** Works from timeline and review contexts; zoom + dismiss gestures don't conflict.

---

### LL-037 · Fetch/refresh + loading/error infrastructure
**Instructions:**
- Shared view-model pattern: `Loadable<T>` (idle/loading/loaded/failed), fetch-on-appear with staleness guard (don't refetch on every tab switch within ~60s), pull-to-refresh everywhere lists exist.
- Error rendering: inline retry affordance, calm copy, never a raw error string.

**AC:** Dev-mode network kill on every screen produces a designed error state with working retry.

---

## Phase 3 — Pairing

### LL-038 · Partner search + send request
**Instructions:**
- Us tab (unpaired state): "Pair with your partner" section → search by handle via the LL-007 RPC → result row shows ring, name, handle → "Send request" inserts `couples` pending row.
- Copy stays pressure-free (solo is first-class): this UI is quiet, not a nag banner.

**AC:** Request lands as pending; searching yourself is blocked with friendly copy.

---

### LL-039 · Incoming request: accept/decline
**Instructions:**
- Unpaired Us tab surfaces incoming pending requests (fetch-on-appear — no push, no realtime): inviter's ring/name/handle, Accept / Decline.
- Accept → status `accepted`, `accepted_at`; `SessionStore.couple` refreshes; the app flips to paired state everywhere (ring seam, shared queries) without relaunch. Then immediately present LL-044's share-existing-ideas sheet.
- Decline → status `declined`; inviter simply sees no active request on next refresh (no shaming notification).

**AC:** Accept flips the whole app to paired state live; decline allows a fresh request later (constraint permits new pending after declined).

---

### LL-040 · Cancel outgoing request
**Instructions:** Pending-outgoing state in Us tab shows who was invited + "Cancel request" → status `cancelled`.

**AC:** After cancel, both sides can initiate fresh requests.

---

### LL-041 · Crossed-invite UX
**Instructions:**
- DB already forbids duplicate pending pairs (LL-003). In the send flow, first check for an incoming pending from that same user; if found, present it as "«name» already invited you" with Accept right there instead of erroring.
- Handle the race (both send simultaneously): on unique-violation error from insert, refetch and show the incoming request.

**AC:** Simulated race resolves into one couple, never two rows or a dead-end error.

---

### LL-042 · Paired app state
**Instructions:**
- `SessionStore` resolves the accepted couple + partner profile at launch/refresh; expose `partner: UserProfile?`.
- All idea queries switch from solo-only to solo+couple scope automatically (already written that way in LL-027 — verify).
- Handle the edge: partner ended the relationship on their device → my next refresh flips me to unpaired UI, history intact.

**AC:** Kill/relaunch in paired state restores partner context without visible flash of solo UI.

---

### LL-043 · Seam ring integration
**Instructions:**
- Us tab header shows the couple ring (partnerA color → plum → partnerB color seam, initials of both) when paired; solo ring otherwise. Never render a seam with a placeholder color pre-pairing (design rule).

**AC:** Both partners see the identical blend regardless of who's viewing; color changes propagate.

---

### LL-044 · Bring solo history into the pairing
**Instructions:**
- Post-accept sheet (both sides, for their own solo ideas): multi-select list of the user's solo ideas ("Share any of these with «partner»?") → selected ideas get `couple_id` set. Explicit per-idea, skippable, **and** permanently re-accessible later from Us tab ("Share past ideas") — not a one-time window.
- Nothing is ever auto-shared. Completed solo ideas + their reviews are shareable too (they join the shared timeline).

**AC:** Skipping shares nothing; sharing 3 of 10 ideas moves exactly those into the shared list on both devices.

---

### LL-045 · Us tab: relationship dates + derived stage
**Instructions:**
- Paired state: editable `dating_since`, `engaged_on`, `married_on` (each independently nullable; either partner edits — last write wins is fine for MVP).
- Display derived stage (married > engaged > dating) and headline durations in Fraunces display voice ("Three years together" — computed from the earliest relevant date).
- Show upcoming anniversary dates passively (no notifications — that's a future feature).

**AC:** Setting only `married_on` shows married stage; clearing it falls back correctly; both partners see edits after refresh.

---

### LL-046 · End relationship flow
**Instructions:**
- Us tab, deliberately buried (settings-ish placement), strong confirmation copy explaining exactly what happens: "Your shared history stays visible to both of you. You'll each continue with your own account."
- Sets `ended` + `ended_at`. App flips to unpaired; shared ideas/reviews remain readable (LL-009/010), not editable; timeline keeps rendering the ex-partner's reviews.

**AC:** Post-end: shared history readable on both devices, no edits possible on shared ideas, both users can pair anew.

---

## Phase 4 — Shared idea behavior

### LL-047 · Shared Plan list
**Instructions:**
- Verify/finish LL-027's couple scope: both partners see all `visibility='shared'` couple ideas; each partner's own `private` ideas appear only to them (mixed list, no visual tell for MVP since visibility UI is hidden — but the query must already respect it).
- Card top bar = creator's current profile color; meta line credits creator by name ("added by Jordan").

**AC:** Two devices, two accounts: creating on one appears on the other after pull-to-refresh, correctly attributed and colored.

---

### LL-048 · Either-partner completion
**Instructions:**
- Confirm `complete_idea` RPC works for the non-creator partner (RLS test exists in LL-016; this ticket is the UI verification + copy: attribution is not shown for who completed — completion belongs to the couple).

**AC:** Partner B completes partner A's idea; it enters *both* partners' needs-review lists (each owes their own review).

---

### LL-049 · Side-by-side independent reviews
**Instructions:**
- Idea detail + timeline entries render up to two review blocks, one per partner: each with that partner's ring, stars, photos, text. Never merged, never averaged in-couple.
- States to design: only you reviewed / only partner reviewed ("Jordan's review · yours pending" with gold badge) / both reviewed / (ended couple) partner review read-only.

**AC:** All four states render; partner's pending state never blocks viewing your own review.

---

### LL-050 · Per-user badge logic under pairing
**Instructions:**
- Verify needs-review is strictly per-user: partner reviewing does not clear *my* dot; my review clears mine even if partner hasn't.

**AC:** Two-device test matrix passes (4 combinations of reviewed/not).

---

### LL-051 · Partner color propagation
**Instructions:**
- Partner profile (name/color) is fetched with couple context and cached in `SessionStore`; all attribution UI reads it live. Partner changing their color updates my UI on next refresh.

**AC:** No hardcoded rose/teal assumptions anywhere — two partners who both picked gold still render correctly (identical colors allowed; the seam ring blends gold→plum→gold and still reads as paired).

---

## Phase 5 — Community (Discover)

> App Review note: LL-056–LL-058 are not optional polish. Guideline 1.2 (user-generated content) requires reporting, blocking/hiding, and a moderation path **at first submission** of any build containing the Discover feed.

### LL-052 · Share to community
**Instructions:**
- From a completed idea's detail: "Share to community" → photo selection grid drawing from **both** partners' review photos. Default-select only the sharer's own photos; partner's photos are individually opt-in (soft-consent middle ground — same schema, kinder default).
- On confirm, a `share_idea(idea_id, photo_ids)` RPC/Edge Function: validates the caller is on the couple, copies each selected photo from `review-photos` to `shared-photos/{idea_id}/{photo_id}.jpg` (server-side copy — client never gets write access to the public bucket), sets `shared_at` + `shared_photo_ids`.
- Shared state visible on the idea afterward ("Shared with the community · jul 16").

**AC:** Shared idea appears in Discover for a third account; photos load from the public bucket; unshared partner photos never leave the private bucket.

---

### LL-053 · Discover feed
**Instructions:**
- Replace the placeholder tab: list/feed of the `shared_ideas` view, newest `shared_at` first, paginated. Card: first shared photo (if any), title, location address line, avg rating + count in mono ("4.5 avg · 3 couples"). Anonymous — no couple identity shown.
- Exclude my own couple's shared ideas from my feed (I have them in my timeline already) — or include with an "shared by you" marker; pick one (recommended: include with marker, simpler and self-verifying).
- Map view explicitly deferred; feed only.

**AC:** Feed paginates; ideas with zero photos render a clean text-first card.

---

### LL-054 · Average rating semantics
**Instructions:**
- The view's `avg_rating` covers all reviews on the shared idea itself. Copy the outline's future-proofing note into the view definition as a comment: when `origin_idea_id` copying ships post-MVP, the aggregate should traverse origin links. No MVP behavior change — this ticket is finalizing the calculation + display rounding (1 decimal).

**AC:** Rating matches hand-computed value across seeded reviews; ideas with one review show "· 1 couple" grammar correctly.

---

### LL-055 · Community idea detail
**Instructions:**
- Tap-through from feed: full description, shared photos (full-screen viewer reuse), location (open in Maps), avg rating. Actions: report (LL-056), hide (LL-057). No copy-to-my-ideas in MVP (`origin_idea_id` unused) — do not add a save button that fakes it.

**AC:** Detail renders from view columns only (proves no private-column leakage).

---

### LL-056 · Report content
**Instructions:**
- Migration: `reports` table (`id`, `idea_id`, `reporter_id`, `reason` enum: inappropriate/spam/other, `note`, `created_at`, `resolved_at`). RLS: insert own, select none (client), admins read via service role.
- UI: report sheet from community detail with reason picker; confirmation copy ("Thanks — we'll take a look").
- Rate-limit: one open report per (idea, reporter) via unique partial index.

**AC:** Report row lands; duplicate report by same user is absorbed gracefully.

---

### LL-057 · Hide content
**Instructions:**
- Migration: `hidden_ideas` (`user_id`, `idea_id`, unique pair). Feed and detail queries exclude hidden ideas for that user. "Hide" action on report confirmation and as standalone menu item (hide-on-report should be automatic — reporter never sees the content again regardless of moderation outcome).
- MVP note: hiding is per-idea; per-couple blocking is impossible while community is anonymous — document this as the accepted scope.

**AC:** Hidden idea vanishes from feed immediately (local filter) and stays gone after refresh (server filter).

---

### LL-058 · Moderation path (admin)
**Instructions:**
- `users.is_admin boolean default false` migration (settable only via SQL).
- Takedown mechanism: admin RPC `unshare_idea(idea_id)` (service-role/admin-only) that nulls `shared_at`, clears `shared_photo_ids`, deletes `shared-photos/{idea_id}/*`. The couple's private idea/reviews are untouched — moderation removes from community only.
- Minimal ops process documented in `docs/moderation.md`: reports checked via Supabase dashboard SQL on a stated cadence; support email address published in the app (required by App Review for UGC apps) — add the email to the Us tab settings/about screen.

**AC:** Admin takedown removes the idea from Discover and its photos from the public bucket within one action; reporter's `resolved_at` settable.

---

### LL-059 · Un-share own idea
**Instructions:**
- Either partner can un-share (symmetry with unilateral share): action on their shared idea → same cleanup as LL-058's RPC but authorized for couple members. Nearly free once LL-058 exists, and materially improves the consent story for the unilateral-share tradeoff.

**AC:** Un-shared idea leaves Discover; public photos deleted; idea can be re-shared later with a fresh photo selection.

---

## Phase 6 — Ship preparation

### LL-060 · Empty states, every screen
**Instructions:**
- Plan (per design HTML: "Nothing planned yet"), Review ("Nothing to review — go live a little"tone TBD, keep gentle), Timeline (first-memory prompt), Discover (pre-content community copy), Us unpaired (quiet pairing invitation), search-no-results, photo-less review. All use `EmptyState` component, Fraunces headline, one primary action where sensible.

**AC:** Fresh account tour hits zero blank screens.

---

### LL-061 · Offline & error polish pass
**Instructions:**
- Audit every mutation for: double-submit protection, failure toast/inline with retry, optimistic UI rollback correctness. Audit every list for LL-037 compliance. Specifically test: submit review offline, complete idea offline, accept pairing offline.

**AC:** Scripted airplane-mode walkthrough produces no crashes, no silent data loss, no stuck spinners.

---

### LL-062 · Image caching
**Instructions:**
- Add a caching image loader (Nuke via SPM, or a thin `URLCache`-backed `AsyncImage` replacement) for timeline, review, and feed photos; memory+disk cache; downsampled decoding for grid thumbnails (decode at display size — the single-resolution storage decision makes this matter).

**AC:** Scrolling a 60-entry timeline the second time triggers zero network requests; memory stays flat.

---

### LL-063 · Accessibility pass
**Instructions:**
- Dynamic Type through XL on all screens (Fraunces display lines wrap, never truncate meaning); VoiceOver labels for rings ("Jordan and Maya, paired"), stars ("4 of 5 stars"), badge dot; 44pt targets audited; contrast check the palette on paper/card (rose on card passes; verify goldTint text combos).

**AC:** Full flow completable with VoiceOver; no text clipped at XL.

---

### LL-064 · App icon + launch screen
**Instructions:**
- Icon derived from the seam ring mark (conic rose→plum→teal on paper); include iOS 26 variants required by the asset catalog. Launch screen: plain paper background, nothing clever (fast-feeling).

**AC:** Icon legible at 60pt; no launch flash between launch screen and RootView.

---

### LL-065 · Privacy policy + App Privacy labels
**Instructions:**
- Write and host the privacy policy (photos, relationship dates, and location strings are sensitive — say plainly what's stored, that EXIF/GPS is stripped, that community sharing is explicit and reversible).
- Fill App Store Connect privacy labels: contact info (name), user content (photos, other), identifiers (user ID), location? — **no**, you never collect device location (LL-026 stores typed/searched place data as user content, not location data collected from the device; document the reasoning).

**AC:** Policy URL live; labels match actual data flows exactly.

---

### LL-066 · Production environment cutover
**Instructions:**
- Apply the full migration set to prod (`supabase db push` against prod after review); run LL-016 suite against prod once; configure prod SIWA credentials (LL-012 doc); create prod buckets + policies; enable backups verified; set the prod xcconfig; smoke-test a real sign-in against prod.

**AC:** Prod parity checklist complete; dev keys absent from the release build (verify via `strings` on the binary or build settings audit).

---

### LL-067 · TestFlight beta
**Instructions:**
- Internal build first; then external group of 3–5 real couples + at least 2 solo users (solo-first philosophy needs solo testers). Provide a one-page "what to try" script covering the full loop + pairing + community. Collect via a shared doc/TestFlight feedback; triage into fix tickets before submission.

**AC:** At least one couple completes Plan→Complete→both-Review→Share end-to-end on their own devices.

---

### LL-068 · App Review preparation
**Instructions:**
- Reviewer notes: demo Apple ID unnecessary (SIWA works with reviewer's account) but provide a **pre-paired pair of demo accounts** anyway via a documented test login path if SIWA-only blocks them — if that's infeasible, request App Review's SIWA flow and document pairing steps; include screenshots of report/hide/moderation for the 1.2 UGC review.
- Checklist in `docs/app-review.md`: account deletion reachable in ≤3 taps from settings ✓, UGC report ✓, UGC hide ✓, moderation contact email in-app ✓, privacy labels ✓, SIWA as sole login is compliant (4.8 requires SIWA *presence* when third-party logins exist — SIWA-only is fine) ✓.

**AC:** Every checklist item demonstrable in the submitted build.

---

### LL-069 · App Store listing
**Instructions:**
- Name, subtitle, description leading with the philosophy (consistent shared experiences; works solo); 6–8 screenshots from real seeded data styled on-palette (Plan, detail, review composer, timeline, seam ring/Us, Discover); keywords; category Lifestyle; age rating questionnaire (UGC → likely 12+/13+ depending on answers).

**AC:** Listing complete in App Store Connect; screenshots at all required sizes.

---

### LL-070 · Submit + launch ops
**Instructions:**
- Submit for review. Prepare day-one ops: moderation cadence live (LL-058 doc), support email monitored, Supabase prod dashboards checked (auth errors, storage growth), a `hotfix` branch strategy, and version 1.0.1 milestone open for post-launch fixes.

**AC:** App approved and released; first week's moderation + support rota assigned (even if the rota is just you).

---

## Deliberately not ticketed (deferred, per outline)

Realtime subscriptions · push notifications & anniversary reminders · map-based discovery · copy-community-idea (`origin_idea_id`) · thumbnails/multi-resolution · favorites · filters/tags · reflection prompts · seasonal & personalized recommendations · partner-level `visibility` UI ("surprise dates") · statistics. Schema and RLS for `visibility` and `origin_idea_id` ship in Phase 0 so none of these require restructuring.

---

## Dependency summary (critical path)

```
LL-001 → LL-002..006 (schema) → LL-007..011 (RLS/storage) → LL-016 (tests)
LL-012 ─┐
LL-013 → LL-014 → LL-015 ─┤
                          ├→ LL-017 → LL-018..023 (Phase 1)
                          │        → LL-024..037 (Phase 2, solo loop)
Phase 2 complete ─────────┴→ LL-038..046 (Phase 3, pairing)
Phase 3 → LL-047..051 (Phase 4) → LL-052..059 (Phase 5)
All → LL-060..070 (Phase 6)
```

Phase 5 is severable: LL-024's Discover placeholder plus removing the share entry point yields a valid TestFlight build after Phase 4 if momentum matters. Phases 2→3 must stay strictly ordered.

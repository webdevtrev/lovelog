> Original product outline, kept for background. Where it disagrees with `docs/build-plan.md` or `docs/data-model.md`, those win (for example, the app now uses a `profiles` table, review photos are their own table, and Discover ships with a map).

# Love Log

Love Log is an iOS app built with **SwiftUI** and **Supabase** that helps couples intentionally invest in their relationship by planning, experiencing, reflecting on, and sharing meaningful dates.

The philosophy is that great relationships are built through consistent shared experiences rather than simply maintaining a list of places to go. Love Log works for your relationship whether or not your partner is on the app — pairing unlocks shared planning and shared memories, but solo use is a first-class way to use the product, not a degraded version of it.

---

# Core User Flow

## 1. Pair with Your Partner

Each user creates a profile and can optionally connect with their significant other. **A partner does not need to download the app** — all core features work fully for a solo user, with their actions simply not tied to a couple.

Pairing is an **in-app request**: sent and received within the app (no deep links/invite codes for MVP).

Once accepted, partners are **fully symmetric** — inviter/invited only matters during the pairing request itself and has no bearing on permissions or UI afterward.

**`couples.status`**: `pending` → `accepted` → `ended` (plus `declined`/`cancelled` for unaccepted requests). The `ended` state exists so a couple's shared history is preserved (never deleted) if the relationship ends.

**Relationship stage & anniversaries**: `couples` also tracks key relationship dates so couples can see anniversaries properly:
- `dating_since` (nullable date)
- `engaged_on` (nullable date)
- `married_on` (nullable date)

Current relationship stage is *derived* from these (married > engaged > dating), rather than stored separately, so the two can never disagree.

**Bringing solo history into a new pairing**: pairing never auto-shares anything. After pairing, the user is gently offered the option to selectively share existing solo ideas with their new partner (not a one-time-only window — they can always share more later). Nothing is shared without explicit per-idea action.

---

## 2. Create Date Ideas

Users can save ideas for dates they want to do together — or solo, if unpaired. Ideas represent future experiences rather than public recommendations.

**`ideas` table:**
- `id`
- `creator_id`
- `couple_id` (nullable — supports solo users)
- `title`
- `description`
- `location` (lat/lng + address string)
- `status` (enum: `idea` / `completed`)
- `scheduled_at` (nullable timestamp)
- `completed_at` (nullable timestamp)
- `visibility` (`private` / `shared`) — partner-level visibility; schema in place, not exposed in MVP UI (supports future "surprise date" use case)
- `shared_at` (nullable timestamp) — community-level: set only via explicit "share to community" action, separate from partner-level `visibility`
- `shared_photo_ids` (array) — which specific review photos (from either partner) the user chose to include when sharing
- `origin_idea_id` (nullable, self-referencing FK) — tracks provenance when an idea is copied from a community-shared idea; schema in place, not used in MVP

---

## 3. Complete a Date

Either partner can mark a shared idea as completed — no restriction to the original creator.

Completing an idea:
- Sets `status = completed` and `completed_at`
- Does **not** require the idea to have been in a "planned" state first — retroactive/spontaneous completion is fully supported (there is no separate `planned` status; `scheduled_at` being set is just informational)
- Surfaces the idea in each partner's **Review tab** with an **in-app tab badge** (no push notifications for MVP)

"Needs review" is computed per-user at query time: `status = completed AND no review row exists for (idea_id, user_id)` — not stored as a status.

---

## 4. Reflect on the Experience

After a completed date, each partner leaves their own **independent** review — their own star rating and their own photos. Reviews are not shared/merged; the app shows each partner's rating and photos separately.

**`review` table:**
- `id`
- `idea_id` (FK)
- `user_id` (FK — whose review this is)
- `rating` (1–5 stars)
- `photos` (array / storage refs)
- `text` (optional written reflection)
- `created_at`

Once the community discovery feature exists, average rating across all couples who completed a given (or copied) idea is computed on the fly from these rows — no additional schema needed.

---

## 5. Share Successful Dates

Completed dates can become recommendations for other couples — an authentic alternative to generic "50 best date ideas" lists.

- Sharing is an **explicit user action** (not automatic from completion or `visibility = shared`)
- **Either partner can share unilaterally** — no dual-consent required. (Note: this means one partner's photos could be shared without their explicit sign-off — a reasonable v1 trust assumption for a couple, worth keeping `shared_at` easily nullable in case a future "un-share" feature is needed.)
- When sharing, the user chooses which photos (from either partner's review) to include
- What's shown to the community: title, description, location (for map-based discovery, post-MVP), and selected photos
- Average rating across all couples who've done the idea is shown in discovery

---

# Technical Stack

## Frontend
- **SwiftUI** — chosen deliberately over React Native for this iOS-only app: no cross-platform bridge overhead, most direct path to a native, HIG-following feel, and simpler access to native photo/camera APIs (central to the reflection feature)
- Native iOS experience, following Apple's Human Interface Guidelines

## Backend
**Supabase** (Postgres + Auth + Storage)

### Auth
- **Sign in with Apple only for MVP**, via Supabase Auth
- `public.users` is a separate profile table, foreign-keyed to `auth.users.id` (standard Supabase pattern); RLS policies key off `auth.uid()`
- Additional providers (email/password, etc.) can be added later without restructuring `users`

### Photo Storage
- Supabase Storage (buckets)
- Photos are **compressed client-side before upload**: resized to a max dimension (~1600–2000px), JPEG at ~70–80% quality — single resolution, no separate thumbnails for MVP
- **Display**: center-weighted crop (`ScaledToFill` + `.clipped()`) for thumbnails/grids; full uncropped image always available on tap (memory timeline, full-screen viewer)

### Realtime
- None for MVP — fetch-on-appear + pull-to-refresh instead of live subscriptions

### Row-Level Security
- Policies scoped by `couple_id` / `creator_id`, keyed off `auth.uid()` — this is what actually enforces private vs. shared data, not just a UI toggle

### Tables

**`users`**
- `id` (FK to `auth.users.id`)
- `name`
- `handle`
- `color`
- `onboarding_status`
- `archived` (boolean)

**`couples`**
- `id`
- `inviter_id`
- `invited_id`
- `status` (enum: `pending` / `accepted` / `declined` / `cancelled` / `ended`)
- `dating_since` (nullable date)
- `engaged_on` (nullable date)
- `married_on` (nullable date)

**`ideas`**
- `id`
- `creator_id`
- `couple_id` (nullable — supports solo users)
- `title`
- `description`
- `location` (lat/lng + address string)
- `status` (enum: `idea` / `completed`)
- `scheduled_at` (nullable timestamp)
- `completed_at` (nullable timestamp)
- `visibility` (`private` / `shared`) — partner-level; schema in place, not exposed in MVP UI
- `shared_at` (nullable timestamp) — community-level, set only via explicit share action
- `shared_photo_ids` (array) — selected photos from either partner's review
- `origin_idea_id` (nullable, self-referencing FK) — provenance when copied from a community idea; schema in place, not used in MVP

**`review`**
- `id`
- `idea_id` (FK)
- `user_id` (FK — whose review this is)
- `rating` (1–5 stars)
- `photos` (array / storage refs)
- `text` (optional written reflection)
- `created_at`

---

# Product Vision

Love Log sits somewhere between:
- A relationship journal
- A shared bucket list
- A memory book
- A recommendation network

Unlike social media, the emphasis is on strengthening one relationship first. It works for your relationship whether or not your partner ever downloads the app — solo use is fully supported, not a fallback mode. Sharing to the wider community is optional and happens only after experiences have actually been lived.

---

# Design Principles

- Feel like a native iOS app, following Apple's Human Interface Guidelines
- Keep the interface clean, approachable, and free of unnecessary complexity
- Prioritize meaningful relationship value over engagement metrics — **no streaks, no daily-open incentives, no guilt-based notifications, no pressure to pair up**
- Solo use is a first-class experience, not a lesser one

---

# MVP

The initial version of Love Log focuses on delivering the complete relationship loop with as little complexity as possible: **Plan → Experience → Reflect → Share**

### User Accounts
- Create an account (Sign in with Apple)
- Complete onboarding
- Customize profile
- Optionally pair with a partner (in-app request/accept flow); fully functional if unpaired

### Date Planning
- Create date ideas (title, description, location, optional scheduled date)
- View a shared list of planned dates
- Mark dates as completed (either partner)

### Reflection
- Leave an independent review after completion (1–5 stars, photos, optional text)
- "Needs review" surfaced via in-app tab badge
- Timeline of shared memories

### Discovery
- Share a completed idea to the community (explicit action, choose which photos)
- Browse shared ideas from other couples as a **list/feed** (map included — see Dec 2026 decisions)
- See average rating across couples who've completed that idea

### Couple Profile
- Track `dating_since` / `engaged_on` / `married_on` (nullable, independently)

---

# Potential Future Features

**Deferred with schema already in place:**
- Map-based discovery (location field already exists on `ideas`)
- Un-sharing a shared idea (clear `shared_at`)
- Photos attached to memories *(already built into MVP via `review.photos`)*
- Statistics — total dates, favorite activities, etc. (computable from existing data)

**Deferred, no schema impact:**
- Push notifications (in-app badges cover MVP; additive infrastructure later)
- Thumbnails / multiple image resolutions

**Anniversary reminders** *(paired with push notifications — this is likely the strongest reason to build push infra)*
- Proactive notification: "You have an anniversary coming up — want to plan a date?"
- Deep-links back into idea creation, closing the loop back to Date Planning
- Requires push notification infrastructure (cannot work via in-app badges alone)

**Genuinely new — need their own design pass:**
- Favorite / "repeat-worthy" dates (`is_favorite` field or join table)
- Seasonal date suggestions (needs tagging + a recommendation approach)
- Filters — budget, indoor/outdoor, duration (needs structured metadata fields on `ideas`)
- Personalized recommendations based on past reviews (real recommendation-engine feature; needs data volume — a v2+ concern)
- Reflection prompts after each date (content/copywriting task, low schema impact)

**Suggested rough roadmap order:**
Map view → Push notifications & anniversary reminders → Favorites → Filters → Reflection prompts → Seasonal suggestions → Personalized recommendations

---

# Design decisions — Dec 2026 audit

These update the sections above where they conflict.

**Offline partner (partner on this phone)**
- A solo user can add a partner who isn't on Love Log (name + color). Both people plan and review on the one phone.
- Review flow hands off: after the app-holder saves, "Morgan's turn?" lets the partner write their own independent review on the same phone. Those reviews are tagged "written on Riley's phone".
- When the partner downloads Love Log, the app-holder sends a normal pairing request; on acceptance the partner claims the offline profile and everything (shared ideas, memories, their reviews) moves to their account. They can edit or remove reviews written on the other phone.
- Schema: `users.is_placeholder` (bool) + `users.claimed_by` / `claimed_at`; placeholder users have no `auth.users` row. `review.entered_by_user_id` (who physically entered it). Claim = re-point the placeholder's FKs (couple, reviews, ideas) to the real user.

**Moderation (App Review 1.2)** — ships in MVP
- ··· menu on every community idea (feed, map, detail): Report idea, Block this couple. Report sheet with reasons and an "also block" checkbox.
- Schema: `reports (id, idea_id, reporter_id, reason, note, created_at, resolved_at)`, `blocks (blocker_id, blocked_user_id, created_at)`; feed queries exclude ideas from blocked users/couples.

**Unpair / re-pair**
- Unpair sets `couples.status = ended`. Shared history is archived; both people keep read-only access (Memories → Archive). No copying or splitting.
- Pairing again with the same person reopens the archived couple. Recover-vs-fresh and keep-copy/leave-with-partner choices are removed.

**Sharing solo history after pairing**
- Offered only after the pairing is accepted, as a per-idea checklist with nothing pre-selected. No "share everything" option.

**Reviews**
- A partner's review stays hidden until you've saved your own, so neither rating anchors the other.

**Completing a date**
- Planned idea detail has a "We did this" action (either partner); idea moves to a Lived group on Plan.

**Discover — moved into MVP**
- Map view, sort by nearest (distance), and category tags. Schema: `ideas.tags` (text[] or join table) — needs to be added.
- Published memory detail shows community stats at the bottom (added-by count, avg rating, views, completed). Views need an `idea_views` count or counter column; "added" and "completed" counts use `origin_idea_id`, which is now used in MVP.
- "Unpublish from community" (clear `shared_at`) is in MVP — it sits at the bottom of the published memory detail.

**Removed from MVP UI**
- Profile photo (initial-in-color avatar only), Notifications settings row (no push in MVP), "Recently added by" names on published stats.

**Design system**
- Five tabs: Discover, Plan, Review, Memories, Us. Active tab uses the signed-in person's color.
- Primary buttons, text links and focused inputs also use the signed-in person's color (rose is no longer the universal action color). Ink before a color is chosen in onboarding; an offline partner's review form uses that partner's color; destructive actions use #B42318.
- Memories cards show each partner's rating separately (initial + stars), never averaged. After unpairing, shared memories live in a read-only Memories → Archive.
- Partner colors for launch: clay rose and harbor teal. Each person picks one and their partner gets the other; solo users pick either, and an offline or later partner takes the other. Swapping in Edit Profile swaps both people.
- More colors may come later, so the rule is "partners never share a color", not "there are exactly two". Store `users.color` as a palette key (text, validated against an app-side palette list), not a two-value enum. Adding a color = adding a palette entry; no migration.
- Same-color clash on pairing: the person accepting the request chooses who switches (default: they take another color). Shown in Pairing States, screen 7.
- Warm gold is never a person's color — only needs-review, nudges and stars. Gold ink `#86601F` for gold text (needs review, pending); Muted mark `#948D9E` for empty stars and unchecked boxes.

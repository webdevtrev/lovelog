# Changelog

What changed in each build, newest first. The beta runs on `1.0.0` builds (`1.0.0 (N)`); see `docs/releasing.md`.
Each entry says what a person using the app would notice. Add to **Unreleased** in the PR that changes it, and move it under a
version heading when you cut that version. The date is the day the version was tagged.

Items marked **(community)** are behind the community flag. It is on in Debug builds and in the TestFlight (Release-Dev) build, and off
in Release-Prod until moderation and a support contact exist (P8.3).

## Unreleased

### Added
- **(community)** Discover, Publish and the photo permission switch are now in the TestFlight build, not only local builds.
- Past relationships: after unpairing, the shared history is hidden from Memories and opens from Us → Account → Past relationships, read-only, for both people. Pairing again reopens it. *(PR #33, not merged yet)*

## 1.0.0 — beta builds (builds 1 and 2 were uploaded before this log; not tagged yet)

The first version of the couple loop: plan a date, live it, both review it independently, keep the memories. It works for one person on their own, for two people paired, and for a partner who shares your phone.

### Added
- **Sign in with Apple**, then a short onboarding: your name, a handle and your color (rose or teal; a couple never shares one).
- **Plan:** add date ideas with a title, notes, category, place (search and pick) and an optional date; edit or delete them; cards show who added them.
- **Surprise dates:** with a paired partner who has their own account, an idea can be kept a surprise. Only you see it, marked "Surprise", until you reveal it or mark it done. It's chosen when you create the idea, and the detail page warns that Add to Calendar shows it on a shared calendar.
- **"We did this":** mark a date as lived. It moves out of Plan and starts review.
- **Add to Calendar** for a planned date (write-only; the app can't read your events).
- **Review:** rate a lived date, write what you thought and add photos. A partner's review stays hidden until you have saved yours, and ratings are never averaged inside a couple. A gold dot on the Review tab shows dates still waiting for you.
- **Memories:** a timeline of lived dates with both reviews and the photos, and a full-screen photo viewer.
- **Pairing:** invite someone by handle, accept or decline, and see when your partner has reviewed. You can add a partner who has no account and lives **on this phone**: they review from your phone, and can claim their history later with their own account.
- **Relationship dates:** dating since, engaged, married.
- **Unpairing** keeps your shared history; nothing is split or copied.
- **Us tab:** edit your name, handle and color, an About screen with the version and build, and **Delete account** (also revokes the Sign in with Apple token and clears local data).
- **Sharing with the community (community):** publish a lived date with the photos you pick, browse Discover as a list or map sorted by nearest, add someone else's date to your plans, report it, block the person, and unpublish at any time.
- **Photo permission (community):** on your own photos in a couple's memory, "Let {partner} share this photo" in the full-screen viewer (off by default, and turning it off also removes it from a published date). **Change photos** on a published date, and it keeps its original published time.
- **Version and build number** on About (Us → About): `1.0.0 (build)`, the commit, and which backend the build talks to. Tap to copy for a bug report.

### Fixed
- Pairing requests that fail now say so, and a partner on your phone can be claimed from either side.
- Sign in with Apple pre-fills only your first name.
- On the Discover map, a tapped card opens on top of the map instead of underneath it.
- Offline and double-tap issues: a slow connection or a second tap no longer duplicates or loses a save.

### Under the hood
- Supabase database with row-level security on every table; the rules for pairing, completing, publishing, copying, blocking and deleting live in database functions, covered by 468 database tests and 127 app tests.
- Accessibility pass on every tab; crash and hang reports collected with MetricKit.

## Before 1.0.0

2025–Aug 2026: early prototype of the app (onboarding and partner pages), reset on 2026-08-03 and rebuilt from the build plan starting 2026-12-02. None of that code is in the current app.

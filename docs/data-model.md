# Love Log — Postgres data model (draft 1)

Migrations live in `supabase/migrations/` (timestamped; referred to below as 0001–0006): `0001_love_log_schema.sql` (tables), `0002_love_log_functions.sql` (helpers + RPCs + derived reads), `0003_love_log_rls.sql` (row-level security), `0004_moderation_and_account_deletion.sql` (web admin moderation + account deletion), `0005_photo_storage.sql` (photo bucket + storage rules + purge queue), `0006_schedule_photo_purge.sql` (hourly cleanup job), `0007_schema_gaps.sql` (private ideas, search/handle RPCs, `apple_tokens`, one-active-couple guard, photo consent). `20261203000100_review_status.sql` (0008: `reviewed_by`). `20261205000100_claim_offer.sql` (claim offers; cancelling or declining a claim request). Edge Function: `supabase/functions/purge-photos/index.ts`. Tested end-to-end on Postgres 16 + PostGIS with stubbed Supabase `auth` and `storage` schemas.

## ERD

```mermaid
erDiagram
  auth_users ||--o| profiles : "auth_user_id"
  profiles ||--o{ profiles : "managed_by (offline partner)"
  palette_colors ||--o{ profiles : color
  profiles ||--o{ couples : "inviter_id / invited_id"
  couples ||--o{ ideas : "couple_id (null = solo)"
  profiles ||--o{ ideas : creator_id
  categories ||--o{ ideas : category
  ideas ||--o{ ideas : "origin_idea_id (copied from community)"
  ideas ||--o{ reviews : ""
  profiles ||--o{ reviews : "author_id / entered_by_id"
  reviews ||--o{ review_photos : ""
  ideas ||--o{ idea_shared_photos : "published picks"
  review_photos ||--o{ idea_shared_photos : ""
  ideas ||--o{ idea_views : ""
  ideas ||--o{ reports : ""
  profiles ||--o{ blocks : "blocker_id / blocked_id"

  profiles {
    uuid id PK
    uuid auth_user_id "null for offline partner"
    uuid managed_by "set only for offline partner"
    text name
    text handle "unique, lowercase"
    text color FK
    onboarding_step onboarding_step
  }
  couples {
    uuid id PK
    uuid inviter_id FK
    uuid invited_id FK
    couple_status status "pending/accepted/declined/cancelled/ended"
    uuid claims_placeholder_id "pending claim of offline partner"
    date dating_since
    date engaged_on
    date married_on
    timestamptz ended_at
  }
  ideas {
    uuid id PK
    uuid creator_id FK
    uuid couple_id FK
    text title
    text category FK
    geography location "PostGIS point"
    idea_status status "idea/completed"
    timestamptz scheduled_at
    timestamptz completed_at
    uuid completed_by
    timestamptz shared_at "community publish"
    uuid shared_by
    uuid origin_idea_id FK
  }
  reviews {
    uuid id PK
    uuid idea_id FK
    uuid author_id FK
    uuid entered_by_id FK "whose phone"
    smallint rating "1-5"
    text body
  }
```

## How each product rule is enforced

| Rule | Where |
|---|---|
| Solo-first | `ideas.couple_id` nullable; solo ideas visible only to creator |
| Partner on this phone | placeholder `profiles` row (`managed_by`); `add_offline_partner()`; manager can write reviews as them (`entered_by_id` records the phone) |
| Partner joins later, picks up where they left off | `send_pair_request(to, claims_placeholder)` → `respond_pair_request()` merges placeholder into the real profile; same couple id kept |
| …or asks first (claim offer) | `send_pair_request(to)` to someone whose partner is on their phone stores a claim on that profile; the manager confirms with `respond_pair_request(…, confirm_offer => true)` and the phone profile merges into the sender, same couple id. Without the confirmation the accept is refused as `already paired`. Declining changes nothing; claiming a profile closes every other request pointing at it |
| Partners never share a color | `palette_colors` lookup (add rows for new colors); `set_my_color()` swaps on conflict; accept resolves clashes (accepter switches by default) |
| One active partner at a time | RPC checks + unique index on open pairs |
| Unpair = read-only archive | `end_couple()` sets `ended`; RLS reads ended couples, writes only accepted |
| Re-pair reopens history | `respond_pair_request()` revives the ended couple instead of creating a new one |
| Solo history shared one idea at a time | `share_idea_with_partner(idea)` |
| Mark done (either partner, unscheduled ok) | `complete_idea()` |
| Needs review is computed | `pending_reviews` view (includes offline partner, excludes archive) |
| Partner's review hidden until yours is saved | reviews SELECT policy via `has_reviewed()` |
| But you can see that they've reviewed | `reviewed_by(ideas)` (0008): who has reviewed, nothing else; participants only, archive included |
| Publish with photos from either review; calling it again changes the photos and keeps the original published time and sharer | `publish_idea(idea, photo_ids)`; `idea_shared_photos` |
| Community stats (adds, completed, views, avg) | `community_stats()`; avg spans original + copies |
| Discover list/map, nearest sort, category | `discover_ideas(near, radius, limit, offset, category)`; GiST index on published locations; your own couple's dates (current or past) are left out (0009) |
| Report + block (App Review 1.2) | `reports`, `blocks`, `block_idea_owners()`; blocked owners vanish from feed, map, detail and photos |
| Relationship stage derived | `relationship_stage(couple)` |
| Auto-hide on reports | 3 different reporters (configurable in `app_settings`) hides an idea from the community until an admin acts |
| Web admin moderation | `admins` table + `admin_report_queue()`, `admin_moderate_idea(idea, 'restore' or 'remove')`, `admin_set_suspended()`; every action logged in `moderation_actions` |
| Removed ideas stay removed | `remove` unpublishes and keeps `hidden_at`; `publish_idea()` refuses hidden ideas and suspended users |
| Account deletion keeps a partner's memories | `delete_my_account()`: if another real account is in the couple, the couple ends and the person becomes a tombstone (name only, visible to the former partner); if they're the last account, that couple's ideas, reviews and photos are deleted |
| Private idea ("surprise date") | `ideas.visibility = 'private'`: only the creator can read, edit, delete or complete it; completing it sets `shared`, and a lived idea can't be private (`idea_private_only_while_planned`); it can only start private, and once shared it can't be hidden again (trigger `ideas_surprise_only_at_creation`) |
| One active partner at a time (database level) | trigger `couples_one_active_per_person` refuses a second accepted couple for either person |
| Pairing search | `search_profiles(query)`: handle prefix only, 2+ characters, 10 results; hides yourself, suspended, archived, deleted and people who blocked you |
| Handle check | `handle_available(handle)`: format + case-insensitive uniqueness, your own handle counts as available |
| Partner photos need consent to publish | `review_photos.shareable` (author sets it); `publish_idea` accepts your own photos, or a partner's only if shareable; withdrawing removes it from the published idea |
| At most 6 photos per review | trigger `review_photos_limit` |
| Apple revocation token | `apple_tokens`: service role only, removed with the auth user |
| Photo files cleaned up | any deleted `review_photos` row queues its file in `storage_purge_queue` for a scheduled Edge Function |

## Deviations from the original outline
- `review.photos` array → `review_photos` table (needed so published photo picks can reference real rows).
- `ideas.shared_photo_ids` array → `idea_shared_photos` join table (FK integrity + ordering).
- Tags → one `category` per idea (every screen shows one). Upgrade path: an `idea_categories` join table.
- `users` → `profiles` with its own id, because offline partners have no auth row.

## Table privileges
- RLS decides which rows; grants decide which operations and columns. Both are set explicitly (0010), never left to the environment's defaults.
- `anon` holds nothing. `supabase/tests/database/privileges.test.sql` lists exactly what `authenticated` holds; a new table must revoke, grant and be added there.

## Moderation (web admin tool)
- The admin site signs in with normal Supabase Auth; admins are rows in `admins` (add yourself from the SQL editor). It calls the `admin_*` RPCs, so no service-role key in the browser.
- Report queue groups reports by idea, auto-hidden ones first. **Restore** puts it back and dismisses reports. **Remove** unpublishes, keeps it hidden so it can't be re-published, and marks reports actioned. The couple still sees their own memory either way.
- **Suspend** stops someone publishing and hides everything they've shared.

## Account deletion
| Situation | What happens |
|---|---|
| Partner still has an account | Couple set to `ended`. Ideas, both reviews and photos stay for the partner. Deleted person becomes a tombstone: name kept, login, handle and search presence gone. |
| Deleting person is the last account on that couple (partner already deleted, or only an offline partner) | That couple's ideas, reviews, photos and the couple row are deleted; the leftover tombstone/offline partner is deleted too. |
| Solo ideas, reports, blocks, views | Always deleted. |
| Copies other couples made from Discover | Kept; their `origin_idea_id` is cleared. |
| Auth user | Deleted inside `delete_my_account()`. Deleting from the dashboard directly is blocked (FK `restrict`) so it can't skip these rules. |

## Photo storage
- Private bucket `review-photos`, JPEG only, 5 MB cap. Path: `<author_profile_id>/<review_id>/<uuid>.jpg`; `review_photos.storage_path` stores the same string.
- iOS flow: save review, upload files to that folder, insert `review_photos` rows. Uploads are only allowed into your own (or your offline partner's) review folder, for a date you can still edit.
- A file is readable by exactly the people who can read its `review_photos` row: you, your partner once they've reviewed, the community for published picks (not blocked or hidden), and admins.
- Clients can't delete files. Deleting a photo row (or anything that cascades to it) queues the file; uploads with no row after 24h are swept as orphans.
- `purge-photos` Edge Function runs hourly via pg_cron + pg_net, claims up to 500 paths per round, removes them 100 at a time, and only clears what Storage confirmed. Failures retry after 15 minutes. `admin_purge_backlog()` shows queued and stuck counts for the admin tool.
- Setup: create two Vault secrets (`project_url`, `service_role_key`), deploy with `supabase functions deploy purge-photos --no-verify-jwt`, then run 0006.

## Open items
- Deleting an account does not unpublish a couple's community posts or their public photos (decision: fine for now, revisit).
- The community average includes both partners' ratings of the original idea (decision: allowed). `community_stats()` gives a participant no average until their own review is saved (0009).
- Anyone who took part in a date can unpublish it, including after unpairing (0009): sharing stays reversible.
- Either partner can delete a shared memory, which deletes both reviews and photos (decision: allowed; the app must confirm clearly).
- Any signed-in user can read `suspended_at` on real profiles; hiding it needs a column-grant change plus an admin lookup RPC (Phase 6).
- Admins can currently read every idea, including private and solo ones (`ideas: read` has a blanket `is_admin()` clause); narrow it to reported or published ideas before the admin site.
- New functions in `public` are executable by PUBLIC unless revoked; every migration must `revoke execute ... from public, anon` (a pgTAP guard enforces it).
- App Review 5.1.1(v) requires in-app account deletion. Keeping a deleted user's reviews and photos for their partner is a judgment call; if Review pushes back, switch the tombstone branch to delete that user's reviews too.
- 0006 (pg_cron, pg_net, Vault) and the Edge Function haven't run against a real Supabase project yet; 0001–0005 were tested locally with stubbed `auth` and `storage` schemas.

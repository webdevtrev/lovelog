# Database tests (pgTAP)

Run from the repo root, after `supabase start`:

```sh
supabase db reset --no-seed    # fresh, empty database from supabase/migrations (the tests assume no seed data)
supabase test db     # every *.test.sql here
```

On this machine the Docker socket is OrbStack's: `export DOCKER_HOST=unix://$HOME/.orbstack/run/docker.sock`
(or run `docker context use orbstack`) if `supabase` can't find Docker.

| File | Covers |
| --- | --- |
| `pairing` | add_offline_partner, send/cancel/respond, color clash, claim, re-pair, end_couple, colors, relationship dates |
| `ideas_rls` | who reads/inserts/edits/deletes ideas, complete_idea, share_idea_with_partner, the read-only archive |
| `surprise_ideas` | a surprise starts private and can be revealed; a shared idea can never be hidden |
| `reviews` | the four reviewed/not-reviewed combinations, review writes, phone-only partner reviews, pending_reviews |
| `community` | publish/unpublish, Discover (nearest, radius, paging), stats, add_to_my_plans, reports + auto-hide, block |
| `moderation` | admin RPCs, restore/remove, suspension, purge backlog, admin-only access |
| `deletion` | delete_my_account in every situation (partner stays, last account, phone-only, requests, archive) |
| `storage` | bucket rules, upload/read policies, review_photos paths, purge queue and the purge job's RPCs |
| `schema_gaps` | P0.4: private ideas, search_profiles, handle_available, apple_tokens, privilege guards, photo rules |

## Writing a test

Each file is one transaction that rolls back, so files never affect each other. Copy the header block
(from `begin;` to the line of dashes after `grant execute ...`) from any existing file; it defines:

- `tests.u(n)`: a fixed uuid, so fixtures read `u(1)`, `u(2)`
- `tests.mk_user(n, handle, color)`, `tests.mk_couple(n, a, b, status)`
- `tests.as_user(uuid)`, `as_anon()`, `as_service()`, `as_owner()`: switch role the way a request would
- `tests.affected(sql)`: rows a statement touched, as the current role
- `tests.fails(sql)`: true if the statement raises anything. Prefer `throws_ok` with the message when
  the specific error matters; use `fails` for "this is refused, however"

Every new policy or RPC lands with its test in the same PR. `schema_gaps` also guards that `anon`
holds nothing on public tables and can execute no public function, so a new function must
`revoke execute ... from public, anon` and grant what it needs.

-- =============================================================================
-- Love Log — row-level security
-- =============================================================================
-- Rule of thumb: tables are readable/writable directly for simple, owner-scoped
-- edits; anything that changes state between people goes through an RPC in 0002.
-- =============================================================================

alter table public.palette_colors     enable row level security;
alter table public.categories         enable row level security;
alter table public.profiles           enable row level security;
alter table public.couples            enable row level security;
alter table public.ideas              enable row level security;
alter table public.reviews            enable row level security;
alter table public.review_photos      enable row level security;
alter table public.idea_shared_photos enable row level security;
alter table public.idea_views         enable row level security;
alter table public.reports            enable row level security;
alter table public.blocks             enable row level security;

-- Baseline: nothing for anon.
revoke all on all tables in schema public from anon;

-- -----------------------------------------------------------------------------
-- Lookups: read-only
-- -----------------------------------------------------------------------------
grant select on public.palette_colors, public.categories to authenticated;
create policy "lookups readable" on public.palette_colors for select to authenticated using (true);
create policy "lookups readable" on public.categories     for select to authenticated using (true);

-- -----------------------------------------------------------------------------
-- Profiles
--   * Real profiles are a directory (name, handle, color) — needed for pairing
--     search and "shared by Ava & Noah".
--   * Placeholders are visible only to their manager and whoever they're paired with.
-- -----------------------------------------------------------------------------
grant select, insert on public.profiles to authenticated;
grant update (name, handle, onboarding_step, archived) on public.profiles to authenticated;
-- color changes go through set_my_color() / swap_colors() / pairing so partners
-- never share a color. Create the profile at the name step with any default color
-- (e.g. 'rose'), then set_my_color() at the color step.

create policy "profiles: directory" on public.profiles for select to authenticated
  using (
    auth_user_id is not null
    or id = any (public.actor_ids())
    or exists (select 1 from public.couples c
               where profiles.id in (c.inviter_id, c.invited_id)
                 and public.is_couple_member(c.id, true))
  );

create policy "profiles: create own" on public.profiles for insert to authenticated
  with check (auth_user_id = auth.uid() and managed_by is null);

create policy "profiles: edit self or offline partner" on public.profiles for update to authenticated
  using (id = any (public.actor_ids()))
  with check (id = any (public.actor_ids()));

-- -----------------------------------------------------------------------------
-- Couples: members read (including pending + archived); only relationship dates
-- are directly editable. Everything else is an RPC.
-- -----------------------------------------------------------------------------
grant select on public.couples to authenticated;
grant update (dating_since, engaged_on, married_on) on public.couples to authenticated;

create policy "couples: members read" on public.couples for select to authenticated
  using (inviter_id = any (public.actor_ids()) or invited_id = any (public.actor_ids()));

create policy "couples: members edit dates" on public.couples for update to authenticated
  using (status = 'accepted' and (inviter_id = any (public.actor_ids()) or invited_id = any (public.actor_ids())));

-- -----------------------------------------------------------------------------
-- Ideas
--   read: solo owner, couple members (archive included), or anyone for published
--         ideas whose owners they haven't blocked
--   write: solo owner / accepted-couple members; state columns via RPC only
-- -----------------------------------------------------------------------------
grant select, insert, delete on public.ideas to authenticated;
grant update (title, description, category, place_name, address, location, scheduled_at, visibility)
  on public.ideas to authenticated;

create policy "ideas: read" on public.ideas for select to authenticated
  using (
    (couple_id is null and creator_id = public.current_profile_id())
    or (couple_id is not null and public.is_couple_member(couple_id, true))
    or (shared_at is not null and not public.is_blocked_idea(id))
  );

create policy "ideas: create" on public.ideas for insert to authenticated
  with check (
    creator_id = any (public.actor_ids())
    and status = 'idea' and shared_at is null and origin_idea_id is null
    and (couple_id is null or public.is_couple_member(couple_id))
    and (couple_id is not null or creator_id = public.current_profile_id())
  );

create policy "ideas: edit" on public.ideas for update to authenticated
  using (public.can_edit_idea(id))
  with check (public.can_edit_idea(id));

create policy "ideas: delete" on public.ideas for delete to authenticated
  using (public.can_edit_idea(id) and shared_at is null);

-- -----------------------------------------------------------------------------
-- Reviews
--   * Your own (or your offline partner's) are always visible.
--   * Your partner's becomes visible once you've saved yours.
--   * Other couples never read reviews directly — only community_stats().
-- -----------------------------------------------------------------------------
grant select, insert, delete on public.reviews to authenticated;
grant update (rating, body) on public.reviews to authenticated;

create policy "reviews: read" on public.reviews for select to authenticated
  using (
    author_id = any (public.actor_ids())
    or (
      author_id = any (public.idea_participants(idea_id))
      and public.has_reviewed(idea_id)
      and exists (select 1 from public.ideas i where i.id = idea_id)      -- caller can see the idea
    )
  );

create policy "reviews: write own or offline partner's" on public.reviews for insert to authenticated
  with check (
    author_id = any (public.actor_ids())
    and entered_by_id = public.current_profile_id()
    and author_id = any (public.idea_participants(idea_id))
    and public.can_edit_idea(idea_id)
    and exists (select 1 from public.ideas i where i.id = idea_id and i.status = 'completed')
  );

create policy "reviews: edit own or offline partner's" on public.reviews for update to authenticated
  using (author_id = any (public.actor_ids()) and public.can_edit_idea(idea_id));

create policy "reviews: delete own or offline partner's" on public.reviews for delete to authenticated
  using (author_id = any (public.actor_ids()) and public.can_edit_idea(idea_id));

-- -----------------------------------------------------------------------------
-- Review photos: follow the review; published picks are public to the community.
-- -----------------------------------------------------------------------------
grant select, insert, delete on public.review_photos to authenticated;
grant update (position) on public.review_photos to authenticated;

create policy "review photos: read" on public.review_photos for select to authenticated
  using (
    exists (select 1 from public.reviews r where r.id = review_id)         -- reviews RLS applies
    or exists (select 1 from public.idea_shared_photos sp
               join public.ideas i on i.id = sp.idea_id
               where sp.photo_id = review_photos.id and i.shared_at is not null
                 and not public.is_blocked_idea(i.id))
  );

create policy "review photos: write" on public.review_photos for all to authenticated
  using (exists (select 1 from public.reviews r
                 where r.id = review_id and r.author_id = any (public.actor_ids())))
  with check (exists (select 1 from public.reviews r
                      where r.id = review_id and r.author_id = any (public.actor_ids())));

grant select on public.idea_shared_photos to authenticated;
create policy "shared photos: read" on public.idea_shared_photos for select to authenticated
  using (exists (select 1 from public.ideas i where i.id = idea_id));       -- ideas RLS applies

-- -----------------------------------------------------------------------------
-- Views, reports, blocks: write-only for the actor, read only your own.
-- (Moderators use the service role / dashboard.)
-- -----------------------------------------------------------------------------
grant select on public.idea_views to authenticated;
create policy "views: own" on public.idea_views for select to authenticated
  using (viewer_id = public.current_profile_id());

grant select, insert on public.reports to authenticated;
create policy "reports: own" on public.reports for select to authenticated
  using (reporter_id = public.current_profile_id());
create policy "reports: file" on public.reports for insert to authenticated
  with check (reporter_id = public.current_profile_id() and status = 'open'
              and exists (select 1 from public.ideas i where i.id = idea_id and i.shared_at is not null));

grant select, insert, delete on public.blocks to authenticated;
create policy "blocks: own" on public.blocks for all to authenticated
  using (blocker_id = public.current_profile_id())
  with check (blocker_id = public.current_profile_id());

grant select on public.pending_reviews to authenticated;

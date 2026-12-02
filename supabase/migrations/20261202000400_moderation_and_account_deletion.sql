-- =============================================================================
-- Love Log — moderation (web admin tool) + account deletion
-- =============================================================================
-- Moderation
--   * Admins are ordinary signed-in profiles listed in public.admins. The web
--     admin tool signs in with Supabase Auth and calls the admin_* RPCs below,
--     so no service-role key ever lives in a browser.
--   * A published idea auto-hides from the community once N different people
--     report it (app_settings.report_auto_hide_threshold, default 3). It stays
--     hidden until an admin restores or removes it.
--   * Every admin (and automatic) action is written to moderation_actions.
--
-- Account deletion (delete_my_account)
--   * Shared couple history survives while another real account is still part
--     of that couple: the partner keeps every idea, both reviews and photos.
--     The deleted person becomes a tombstone profile (name kept, account,
--     handle and login gone) visible only to their former partner.
--   * When the deleting user is the last account attached to a couple (partner
--     already deleted, or only an offline partner they managed), that couple's
--     ideas, reviews and photos are deleted with them. Solo ideas always go.
--   * Photo files are queued in storage_purge_queue for a scheduled Edge
--     Function to delete from the bucket (Supabase blocks deleting storage
--     objects from SQL).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Profiles: tombstones + suspension
-- -----------------------------------------------------------------------------
alter table public.profiles
  add column deleted_at   timestamptz,
  add column suspended_at timestamptz;

alter table public.profiles drop constraint profile_kind;
alter table public.profiles add constraint profile_kind check (
  -- real account
  (auth_user_id is not null and managed_by is null and deleted_at is null)
  -- offline partner ("partner on this phone")
  or (auth_user_id is null and managed_by is not null and handle is null and deleted_at is null)
  -- deleted account kept only so a partner's shared memories stay intact
  or (auth_user_id is null and managed_by is null and handle is null and deleted_at is not null)
);

-- Deleting an auth user directly (e.g. from the dashboard) must not cascade
-- through a partner's memories: go through delete_my_account() instead.
alter table public.profiles drop constraint profiles_auth_user_id_fkey;
alter table public.profiles
  add constraint profiles_auth_user_id_fkey foreign key (auth_user_id)
  references auth.users (id) on delete restrict;

-- -----------------------------------------------------------------------------
-- 2. Ideas: moderation state
-- -----------------------------------------------------------------------------
alter table public.ideas
  add column hidden_at     timestamptz,        -- hidden from the community (auto or admin)
  add column hidden_reason text;

drop index if exists public.ideas_shared_idx;
drop index if exists public.ideas_shared_geo;
create index ideas_shared_idx on public.ideas (shared_at desc) where shared_at is not null and hidden_at is null;
create index ideas_shared_geo on public.ideas using gist (location) where shared_at is not null and hidden_at is null;

-- -----------------------------------------------------------------------------
-- 3. Admin + settings + audit tables
-- -----------------------------------------------------------------------------
create table public.admins (
  profile_id  uuid primary key references public.profiles (id) on delete cascade,
  created_at  timestamptz not null default now()
);

create table public.app_settings (
  key    text primary key,
  value  jsonb not null
);
insert into public.app_settings (key, value) values ('report_auto_hide_threshold', '3');

create type public.moderation_action as enum
  ('auto_hide', 'restore_idea', 'remove_idea', 'suspend_user', 'unsuspend_user');

create table public.moderation_actions (
  id          uuid primary key default gen_random_uuid(),
  admin_id    uuid references public.profiles (id) on delete set null,   -- null = automatic
  action      public.moderation_action not null,
  idea_id     uuid references public.ideas (id) on delete set null,
  profile_id  uuid references public.profiles (id) on delete set null,
  note        text check (char_length(note) <= 2000),
  created_at  timestamptz not null default now()
);
create index moderation_actions_idea_idx on public.moderation_actions (idea_id, created_at desc);

create table public.storage_purge_queue (
  storage_path  text primary key,
  queued_at     timestamptz not null default now()
);

alter table public.admins              enable row level security;
alter table public.app_settings        enable row level security;
alter table public.moderation_actions  enable row level security;
alter table public.storage_purge_queue enable row level security;   -- no policies: service role only

-- -----------------------------------------------------------------------------
-- 4. Helpers
-- -----------------------------------------------------------------------------
create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.admins where profile_id = public.current_profile_id())
$$;

-- Any deleted review photo (direct delete or cascade) queues its file for removal.
create or replace function public._queue_photo_purge()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  insert into public.storage_purge_queue (storage_path) values (old.storage_path)
  on conflict do nothing;
  return old;
end $$;

create trigger review_photos_purge after delete on public.review_photos
  for each row execute function public._queue_photo_purge();

-- Auto-hide once enough distinct people have open reports on an idea.
create or replace function public._auto_hide_on_report()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
declare
  threshold int := coalesce((select (value #>> '{}')::int from public.app_settings
                             where key = 'report_auto_hide_threshold'), 3);
begin
  if (select count(distinct reporter_id) from public.reports
      where idea_id = new.idea_id and status = 'open') >= threshold then
    update public.ideas set hidden_at = now(), hidden_reason = 'auto: ' || threshold || ' reports'
     where id = new.idea_id and hidden_at is null;
    if found then
      insert into public.moderation_actions (action, idea_id, note)
      values ('auto_hide', new.idea_id, threshold || ' open reports');
    end if;
  end if;
  return new;
end $$;

create trigger reports_auto_hide after insert on public.reports
  for each row execute function public._auto_hide_on_report();

-- -----------------------------------------------------------------------------
-- 5. Community reads now skip hidden ideas
-- -----------------------------------------------------------------------------
create or replace function public.is_community_visible(p_idea uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.ideas i
                 where i.id = p_idea and i.shared_at is not null and i.hidden_at is null)
     and not public.is_blocked_idea(p_idea)
$$;

drop policy "ideas: read" on public.ideas;
create policy "ideas: read" on public.ideas for select to authenticated
  using (
    (couple_id is null and creator_id = public.current_profile_id())
    or (couple_id is not null and public.is_couple_member(couple_id, true))
    or (shared_at is not null and hidden_at is null and not public.is_blocked_idea(id))
    or public.is_admin()
  );

drop policy "review photos: read" on public.review_photos;
create policy "review photos: read" on public.review_photos for select to authenticated
  using (
    exists (select 1 from public.reviews r where r.id = review_id)
    or exists (select 1 from public.idea_shared_photos sp
               where sp.photo_id = review_photos.id
                 and (public.is_community_visible(sp.idea_id) or public.is_admin()))
  );

drop policy "reports: file" on public.reports;
create policy "reports: file" on public.reports for insert to authenticated
  with check (reporter_id = public.current_profile_id() and status = 'open'
              and exists (select 1 from public.ideas i where i.id = idea_id and i.shared_at is not null));

-- Admin read access for the web tool
create policy "admins: read profiles" on public.profiles for select to authenticated using (public.is_admin());
create policy "admins: read reports"  on public.reports  for select to authenticated using (public.is_admin());
grant select on public.moderation_actions, public.app_settings to authenticated;
create policy "admins: read actions"  on public.moderation_actions for select to authenticated using (public.is_admin());
create policy "admins: read settings" on public.app_settings for select to authenticated using (public.is_admin());

create or replace function public.discover_ideas(
  p_near extensions.geography default null,
  p_radius_m double precision default null,
  p_limit int default 30,
  p_offset int default 0)
returns table (idea_id uuid, title text, category text, place_name text, location extensions.geography,
               distance_m double precision, shared_at timestamptz, shared_by uuid, avg_rating numeric)
language sql stable security definer set search_path = public, extensions, pg_temp as $$
  select i.id, i.title, i.category, i.place_name, i.location,
         case when p_near is not null and i.location is not null then st_distance(i.location, p_near) end,
         i.shared_at, i.shared_by,
         (select s.avg_rating from public.community_stats(i.id) s)
  from public.ideas i
  where i.shared_at is not null
    and i.hidden_at is null
    and not public.is_blocked_idea(i.id)
    and (p_radius_m is null or p_near is null or st_dwithin(i.location, p_near, p_radius_m))
  order by
    case when p_near is not null then st_distance(i.location, p_near) end nulls last,
    i.shared_at desc
  limit p_limit offset p_offset
$$;

create or replace function public.add_to_my_plans(p_source uuid)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public.current_profile_id();
  new_id uuid;
begin
  insert into public.ideas (creator_id, couple_id, title, description, category, place_name, address, location, origin_idea_id)
  select me, public.active_couple_id(me), s.title, s.description, s.category, s.place_name, s.address, s.location, s.id
  from public.ideas s
  where s.id = p_source and public.is_community_visible(s.id)
  returning id into new_id;
  if new_id is null then raise exception 'idea not available'; end if;
  return new_id;
end $$;

create or replace function public.record_idea_view(p_idea uuid)
returns void language sql security definer set search_path = public, pg_temp as $$
  insert into public.idea_views (idea_id, viewer_id)
  select p_idea, public.current_profile_id()
  where public.is_community_visible(p_idea)
  on conflict do nothing
$$;

-- Publishing: suspended people can't; a removed/hidden idea can't come back by re-publishing.
create or replace function public.publish_idea(p_idea uuid, p_photo_ids uuid[] default '{}')
returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not public.can_edit_idea(p_idea) then raise exception 'not allowed'; end if;
  if exists (select 1 from public.profiles where id = public.current_profile_id() and suspended_at is not null) then
    raise exception 'publishing is turned off for this account';
  end if;
  if exists (select 1 from public.ideas where id = p_idea and hidden_at is not null) then
    raise exception 'this date was removed from the community';
  end if;
  if exists (
    select 1 from unnest(p_photo_ids) as pid
    where not exists (
      select 1 from public.review_photos rp join public.reviews r on r.id = rp.review_id
      where rp.id = pid and r.idea_id = p_idea)
  ) then raise exception 'photo does not belong to this date'; end if;

  update public.ideas set shared_at = now(), shared_by = public.current_profile_id()
   where id = p_idea and status = 'completed';
  if not found then raise exception 'only lived dates can be published'; end if;

  delete from public.idea_shared_photos where idea_id = p_idea;
  insert into public.idea_shared_photos (idea_id, photo_id, position)
  select p_idea, pid, ord - 1 from unnest(p_photo_ids) with ordinality as t(pid, ord);
end $$;

-- -----------------------------------------------------------------------------
-- 6. Admin RPCs (web moderation tool)
-- -----------------------------------------------------------------------------

-- Report queue, one row per idea.
create or replace function public.admin_report_queue(p_status public.report_status default 'open')
returns table (idea_id uuid, title text, shared_by uuid, shared_by_name text, hidden_at timestamptz,
               hidden_reason text, report_count bigint, reasons public.report_reason[], notes text[],
               first_reported_at timestamptz, last_reported_at timestamptz)
language plpgsql stable security definer set search_path = public, pg_temp as $$
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  return query
  select i.id, i.title, i.shared_by, p.name, i.hidden_at, i.hidden_reason,
         count(r.id), array_agg(distinct r.reason), array_remove(array_agg(r.note), null),
         min(r.created_at), max(r.created_at)
  from public.reports r
  join public.ideas i on i.id = r.idea_id
  left join public.profiles p on p.id = i.shared_by
  where r.status = p_status
  group by i.id, p.name
  order by (i.hidden_at is not null) desc, count(r.id) desc, max(r.created_at);
end $$;

-- restore: back in the community, reports dismissed.
-- remove:  unpublished and kept hidden so it can't be re-published; reports actioned.
create or replace function public.admin_moderate_idea(p_idea uuid, p_action text, p_note text default null)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not public.is_admin() then raise exception 'admins only'; end if;

  if p_action = 'restore' then
    update public.ideas set hidden_at = null, hidden_reason = null where id = p_idea;
    update public.reports set status = 'dismissed', resolved_at = now() where idea_id = p_idea and status = 'open';
    insert into public.moderation_actions (admin_id, action, idea_id, note)
    values (public.current_profile_id(), 'restore_idea', p_idea, p_note);
  elsif p_action = 'remove' then
    update public.ideas
       set shared_at = null, shared_by = null,
           hidden_at = coalesce(hidden_at, now()), hidden_reason = coalesce(p_note, 'removed by moderator')
     where id = p_idea;
    delete from public.idea_shared_photos where idea_id = p_idea;
    update public.reports set status = 'actioned', resolved_at = now() where idea_id = p_idea and status = 'open';
    insert into public.moderation_actions (admin_id, action, idea_id, note)
    values (public.current_profile_id(), 'remove_idea', p_idea, p_note);
  else
    raise exception 'unknown action %', p_action;
  end if;
end $$;

-- Suspend: can't publish; everything they shared leaves the community.
create or replace function public.admin_set_suspended(p_profile uuid, p_suspended boolean, p_note text default null)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  update public.profiles set suspended_at = case when p_suspended then now() end where id = p_profile;
  if p_suspended then
    update public.ideas set hidden_at = now(), hidden_reason = 'owner suspended'
     where shared_by = p_profile and hidden_at is null;
  end if;
  insert into public.moderation_actions (admin_id, action, profile_id, note)
  values (public.current_profile_id(), case when p_suspended then 'suspend_user' else 'unsuspend_user' end::public.moderation_action,
          p_profile, p_note);
end $$;

-- -----------------------------------------------------------------------------
-- 7. Account deletion
-- -----------------------------------------------------------------------------
create or replace function public.delete_my_account()
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public.current_profile_id();
  my_auth uuid := auth.uid();
  c public.couples;
  partner uuid;
  partner_is_account boolean;
begin
  if me is null then raise exception 'not signed in'; end if;

  for c in select * from public.couples where me in (inviter_id, invited_id) loop
    partner := case when c.inviter_id = me then c.invited_id else c.inviter_id end;
    select auth_user_id is not null into partner_is_account from public.profiles where id = partner;

    if c.status in ('pending', 'declined', 'cancelled') then
      -- requests never carried shared data
      delete from public.couples where id = c.id;

    elsif partner_is_account then
      -- someone else still has this history: keep it, just end the pairing
      if c.status = 'accepted' then
        update public.couples set status = 'ended', ended_at = now() where id = c.id;
      end if;

    else
      -- last account on this couple (partner deleted, or an offline partner we managed)
      delete from public.ideas where couple_id = c.id;          -- reviews + photos cascade, files queued
      delete from public.couples where id = c.id;
      delete from public.profiles p
       where p.id = partner and p.auth_user_id is null
         and not exists (select 1 from public.couples x where p.id in (x.inviter_id, x.invited_id));
    end if;
  end loop;

  -- solo ideas and personal activity
  delete from public.ideas where couple_id is null and creator_id = me;
  delete from public.reports where reporter_id = me;
  delete from public.blocks where blocker_id = me or blocked_id = me;
  delete from public.idea_views where viewer_id = me;
  delete from public.admins where profile_id = me;

  if exists (select 1 from public.couples where me in (inviter_id, invited_id)) then
    -- tombstone: keeps the partner's memories whole
    update public.profiles
       set auth_user_id = null, handle = null, deleted_at = now(), onboarding_step = 'done'
     where id = me;
  else
    delete from public.profiles where id = me;                 -- offline partners cascade via managed_by
  end if;

  delete from auth.users where id = my_auth;
end $$;

-- Tombstones are visible only to former partners (already covered by the
-- "profiles: directory" couple clause); they can't be searched or paired with
-- because send_pair_request requires auth_user_id.

revoke execute on function public._queue_photo_purge() from public, anon, authenticated;
revoke execute on function public._auto_hide_on_report() from public, anon, authenticated;
grant execute on function public.is_admin(), public.is_community_visible(uuid), public.discover_ideas(extensions.geography, double precision, int, int),
  public.add_to_my_plans(uuid), public.record_idea_view(uuid), public.publish_idea(uuid, uuid[]),
  public.admin_report_queue(public.report_status), public.admin_moderate_idea(uuid, text, text),
  public.admin_set_suspended(uuid, boolean, text), public.delete_my_account() to authenticated;
revoke execute on function public.is_admin(), public.is_community_visible(uuid), public.discover_ideas(extensions.geography, double precision, int, int),
  public.add_to_my_plans(uuid), public.record_idea_view(uuid), public.publish_idea(uuid, uuid[]),
  public.admin_report_queue(public.report_status), public.admin_moderate_idea(uuid, text, text),
  public.admin_set_suspended(uuid, boolean, text), public.delete_my_account() from public, anon;

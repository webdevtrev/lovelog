-- =============================================================================
-- Love Log — P0.4 schema gaps (new migration; 0100–0600 are untouched)
-- =============================================================================
--   1. Tighten default privileges (TRUNCATE/REFERENCES/TRIGGER, anon, new functions)
--   2. Private ideas ("surprise dates"): hidden from the partner until completed
--   3. search_profiles(query) and handle_available(handle)
--   4. apple_tokens: service-only store for Sign in with Apple revocation
--   5. One active couple per person, enforced in the database
--   6. Suspension is reversible; discover_ideas page size is capped
--   7. Photos: at most 6 per review; a partner's photo is published only if
--      its author marked it shareable
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Privileges
--    Supabase grants every new table to anon/authenticated by default. 0300 only
--    revoked what existed then, so tables from 0400 on kept TRUNCATE, REFERENCES
--    and TRIGGER (TRUNCATE ignores RLS). Fix now and for every future object.
-- -----------------------------------------------------------------------------
revoke all on all tables in schema public from anon;
revoke truncate, references, trigger on all tables in schema public from anon, authenticated;
do $$ begin
  execute 'revoke maintain on all tables in schema public from anon, authenticated';
exception when others then null;   -- MAINTAIN exists on Postgres 17+ only
end $$;

-- New tables get no automatic access for the API roles; each migration grants what it needs.
alter default privileges in schema public revoke all on tables from anon, authenticated;
-- Functions are executable by PUBLIC unless revoked; a default can't change that, so every
-- new function below revokes explicitly (supabase/tests/database/schema_gaps.test.sql guards this).

-- -----------------------------------------------------------------------------
-- 2. Private ideas (option A: private until completed)
--    A private idea belongs to its creator alone: the partner can't read, edit,
--    delete, complete or be asked to review it. Completing it reveals it.
-- -----------------------------------------------------------------------------
alter table public.ideas
  add constraint idea_private_only_while_planned check (visibility = 'shared' or status = 'idea');

create or replace function public.can_edit_idea(p_idea uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (
    select 1 from public.ideas i
    where i.id = p_idea
      and ((i.couple_id is null and i.creator_id = public.current_profile_id())
           or (i.couple_id is not null and public.is_couple_member(i.couple_id)
               and (i.visibility = 'shared' or i.creator_id = any (public.actor_ids()))))
  )
$$;

drop policy "ideas: read" on public.ideas;
create policy "ideas: read" on public.ideas for select to authenticated
  using (
    (couple_id is null and creator_id = public.current_profile_id())
    or (couple_id is not null and public.is_couple_member(couple_id, true)
        and (visibility = 'shared' or creator_id = any (public.actor_ids())))
    or (shared_at is not null and hidden_at is null and not public.is_blocked_idea(id))
    or public.is_admin()
  );

create or replace function public.complete_idea(p_idea uuid, p_completed_at timestamptz default now())
returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not public.can_edit_idea(p_idea) then raise exception 'not allowed'; end if;
  update public.ideas
     set status = 'completed', completed_at = p_completed_at, completed_by = public.current_profile_id(),
         visibility = 'shared'                       -- a lived date is never a secret from the person who lived it
   where id = p_idea and status = 'idea';
end $$;

-- -----------------------------------------------------------------------------
-- 3. Handle + people search
-- -----------------------------------------------------------------------------
create or replace function public.handle_available(p_handle text)
returns boolean language plpgsql stable security definer set search_path = public, pg_temp as $$
declare h text := lower(btrim(coalesce(p_handle, '')));
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  if h !~ '^[a-z0-9._]{2,30}$' then return false; end if;
  return not exists (select 1 from public.profiles p
                     where lower(p.handle) = h and p.id is distinct from public.current_profile_id());
end $$;

-- Pairing search: handle prefix only (never names), 10 results, no wildcards.
create or replace function public.search_profiles(p_query text)
returns table (id uuid, name text, handle text, color text)
language plpgsql stable security definer set search_path = public, pg_temp as $$
declare
  me uuid := public.current_profile_id();
  q text := ltrim(lower(btrim(coalesce(p_query, ''))), '@');
begin
  if me is null then raise exception 'not signed in'; end if;
  if char_length(q) < 2 then return; end if;
  q := replace(replace(replace(q, '!', '!!'), '%', '!%'), '_', '!_');
  return query
  select p.id, p.name, p.handle, p.color
  from public.profiles p
  where p.auth_user_id is not null and p.handle is not null
    and p.id <> me
    and not p.archived and p.suspended_at is null and p.deleted_at is null
    and lower(p.handle) like q || '%' escape '!'
    and not exists (select 1 from public.blocks b where b.blocker_id = p.id and b.blocked_id = me)
  order by p.handle
  limit 10;
end $$;

revoke execute on function public.handle_available(text), public.search_profiles(text) from public, anon;
grant execute on function public.handle_available(text), public.search_profiles(text) to authenticated;

-- -----------------------------------------------------------------------------
-- 4. Sign in with Apple refresh tokens (Edge Functions only)
-- -----------------------------------------------------------------------------
create table public.apple_tokens (
  auth_user_id   uuid primary key references auth.users (id) on delete cascade,
  refresh_token  text not null,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);
alter table public.apple_tokens enable row level security;        -- no policies: service role only
revoke all on public.apple_tokens from anon, authenticated;
grant select, insert, update, delete on public.apple_tokens to service_role;
create trigger apple_tokens_touch before update on public.apple_tokens
  for each row execute function public.touch_updated_at();

-- -----------------------------------------------------------------------------
-- 5. One active couple per person
--    The unique index only stops the same pair twice. This stops a person being
--    in two accepted couples (e.g. a request accepted after the sender added a
--    phone-only partner). Advisory locks serialise concurrent accepts.
-- -----------------------------------------------------------------------------
create or replace function public._one_active_couple_per_person()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if new.status = 'accepted' then
    perform pg_advisory_xact_lock(hashtextextended(least(new.inviter_id, new.invited_id)::text, 0));
    perform pg_advisory_xact_lock(hashtextextended(greatest(new.inviter_id, new.invited_id)::text, 0));
    if exists (
      select 1 from public.couples c
      where c.id <> new.id and c.status = 'accepted'
        and (c.inviter_id in (new.inviter_id, new.invited_id) or c.invited_id in (new.inviter_id, new.invited_id))
    ) then
      raise exception 'already paired';
    end if;
  end if;
  return new;
end $$;

create trigger couples_one_active_per_person
  before insert or update of status, inviter_id, invited_id on public.couples
  for each row execute function public._one_active_couple_per_person();
revoke execute on function public._one_active_couple_per_person() from public, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 6. Suspension reversible; Discover page size capped
-- -----------------------------------------------------------------------------
create or replace function public.admin_set_suspended(p_profile uuid, p_suspended boolean, p_note text default null)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not public.is_admin() then raise exception 'admins only'; end if;
  update public.profiles set suspended_at = case when p_suspended then now() end where id = p_profile;
  if p_suspended then
    update public.ideas set hidden_at = now(), hidden_reason = 'owner suspended'
     where shared_by = p_profile and hidden_at is null;
  else
    -- only what suspension hid; reported or removed ideas stay hidden
    update public.ideas set hidden_at = null, hidden_reason = null
     where shared_by = p_profile and hidden_reason = 'owner suspended';
  end if;
  insert into public.moderation_actions (admin_id, action, profile_id, note)
  values (public.current_profile_id(), case when p_suspended then 'suspend_user' else 'unsuspend_user' end::public.moderation_action,
          p_profile, p_note);
end $$;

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
  limit least(greatest(p_limit, 0), 100) offset greatest(p_offset, 0)
$$;

-- -----------------------------------------------------------------------------
-- 7. Photos: cap per review, and per-photo consent before a partner's photo is published
-- -----------------------------------------------------------------------------
create or replace function public._limit_review_photos()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  perform 1 from public.reviews where id = new.review_id for update;   -- serialise concurrent inserts
  if (select count(*) from public.review_photos where review_id = new.review_id) >= 6 then
    raise exception 'at most 6 photos per review';
  end if;
  return new;
end $$;

create trigger review_photos_limit before insert on public.review_photos
  for each row execute function public._limit_review_photos();
revoke execute on function public._limit_review_photos() from public, anon, authenticated;

-- Your own photos can always be published by you; a partner's only if they allowed it.
alter table public.review_photos add column shareable boolean not null default false;
grant update (shareable) on public.review_photos to authenticated;

-- Withdrawing consent removes the photo from any published idea.
create or replace function public._unshare_withdrawn_photo()
returns trigger language plpgsql security definer set search_path = public, pg_temp as $$
begin
  delete from public.idea_shared_photos where photo_id = new.id;
  return new;
end $$;

create trigger review_photos_unshare after update of shareable on public.review_photos
  for each row when (old.shareable and not new.shareable) execute function public._unshare_withdrawn_photo();
revoke execute on function public._unshare_withdrawn_photo() from public, anon, authenticated;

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
  if exists (
    select 1 from public.review_photos rp join public.reviews r on r.id = rp.review_id
    where rp.id = any (p_photo_ids) and not rp.shareable and r.author_id <> all (public.actor_ids())
  ) then raise exception 'photo is not marked shareable by its author'; end if;

  update public.ideas set shared_at = now(), shared_by = public.current_profile_id()
   where id = p_idea and status = 'completed';
  if not found then raise exception 'only lived dates can be published'; end if;

  delete from public.idea_shared_photos where idea_id = p_idea;
  insert into public.idea_shared_photos (idea_id, photo_id, position)
  select p_idea, pid, ord - 1 from unnest(p_photo_ids) with ordinality as t(pid, ord);
end $$;

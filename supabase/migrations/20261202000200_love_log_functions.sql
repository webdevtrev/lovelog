-- =============================================================================
-- Love Log — helper functions, RPCs, and derived views
-- =============================================================================
-- All SECURITY DEFINER functions pin search_path and check the caller first.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Identity helpers
-- -----------------------------------------------------------------------------

-- The caller's own profile id.
create or replace function public.current_profile_id()
returns uuid language sql stable security definer set search_path = public, pg_temp as $$
  select id from public.profiles where auth_user_id = auth.uid()
$$;

-- The caller plus any offline partners they manage ("who can I act as?").
create or replace function public.actor_ids()
returns uuid[] language sql stable security definer set search_path = public, pg_temp as $$
  select coalesce(array_agg(p.id), '{}')
  from public.profiles p
  where p.auth_user_id = auth.uid()
     or p.managed_by = (select id from public.profiles where auth_user_id = auth.uid())
$$;

-- The caller's current accepted couple, if any.
create or replace function public.active_couple_id(p_profile uuid default null)
returns uuid language sql stable security definer set search_path = public, pg_temp as $$
  select c.id from public.couples c
  where c.status = 'accepted'
    and coalesce(p_profile, public.current_profile_id()) in (c.inviter_id, c.invited_id)
  limit 1
$$;

-- Is the caller (or someone they act as) in this couple? include_ended => archive access.
create or replace function public.is_couple_member(p_couple uuid, p_include_ended boolean default false)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (
    select 1 from public.couples c
    where c.id = p_couple
      and (c.inviter_id = any (public.actor_ids()) or c.invited_id = any (public.actor_ids()))
      and (c.status = 'accepted' or (p_include_ended and c.status = 'ended'))
  )
$$;

-- People who take part in an idea: the creator if solo, both members if a couple's.
create or replace function public.idea_participants(p_idea uuid)
returns uuid[] language sql stable security definer set search_path = public, pg_temp as $$
  select case when i.couple_id is null then array[i.creator_id]
              else array[c.inviter_id, c.invited_id] end
  from public.ideas i left join public.couples c on c.id = i.couple_id
  where i.id = p_idea
$$;

-- Can the caller edit this idea? (solo owner, or member of an accepted couple — archived couples are read-only)
create or replace function public.can_edit_idea(p_idea uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (
    select 1 from public.ideas i
    where i.id = p_idea
      and ((i.couple_id is null and i.creator_id = public.current_profile_id())
           or (i.couple_id is not null and public.is_couple_member(i.couple_id)))
  )
$$;

-- Has the caller blocked anyone who shared/created this idea's couple?
create or replace function public.is_blocked_idea(p_idea uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (
    select 1 from public.blocks b
    where b.blocker_id = public.current_profile_id()
      and b.blocked_id = any (public.idea_participants(p_idea))
  )
$$;

-- Has the caller saved their own review of this idea? (unlocks the partner's)
create or replace function public.has_reviewed(p_idea uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (select 1 from public.reviews
                 where idea_id = p_idea and author_id = public.current_profile_id())
$$;

-- -----------------------------------------------------------------------------
-- 2. Internal: color clash + placeholder merge
-- -----------------------------------------------------------------------------

-- First active palette color that isn't p_taken.
create or replace function public.other_color(p_taken text)
returns text language sql stable set search_path = public, pg_temp as $$
  select key from public.palette_colors
  where is_active and key <> p_taken
  order by sort_order limit 1
$$;

-- Re-point everything a placeholder owns to the real profile, then delete it.
-- reviews.entered_by_id is deliberately untouched ("written on Riley's phone").
create or replace function public._merge_placeholder(p_placeholder uuid, p_real uuid)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  update public.couples set inviter_id = p_real where inviter_id = p_placeholder;
  update public.couples set invited_id = p_real where invited_id = p_placeholder;
  update public.ideas   set creator_id   = p_real where creator_id   = p_placeholder;
  update public.ideas   set completed_by = p_real where completed_by = p_placeholder;
  update public.ideas   set shared_by    = p_real where shared_by    = p_placeholder;
  update public.reviews set author_id    = p_real where author_id    = p_placeholder;
  delete from public.profiles where id = p_placeholder;
end $$;

revoke all on function public._merge_placeholder(uuid, uuid) from public, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 3. Pairing RPCs
-- -----------------------------------------------------------------------------

-- Add a partner who isn't on the app. They get the color the caller doesn't have.
create or replace function public.add_offline_partner(p_name text)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public.current_profile_id();
  my_color text;
  ph uuid;
  cid uuid;
begin
  if me is null then raise exception 'not signed in'; end if;
  if public.active_couple_id(me) is not null then raise exception 'already paired'; end if;

  select color into my_color from public.profiles where id = me;

  insert into public.profiles (managed_by, name, color, onboarding_step)
  values (me, p_name, public.other_color(my_color), 'done')
  returning id into ph;

  insert into public.couples (inviter_id, invited_id, status, responded_at)
  values (me, ph, 'accepted', now())
  returning id into cid;

  return cid;
end $$;

-- Swap which color each partner uses (works for offline partners too).
create or replace function public.swap_colors()
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public.current_profile_id();
  c public.couples;
  partner uuid;
  my_color text; their_color text;
begin
  select * into c from public.couples where id = public.active_couple_id(me);
  if c.id is null then raise exception 'not paired'; end if;
  partner := case when c.inviter_id = me then c.invited_id else c.inviter_id end;
  select color into my_color from public.profiles where id = me;
  select color into their_color from public.profiles where id = partner;
  update public.profiles set color = their_color where id = me;
  update public.profiles set color = my_color where id = partner;
end $$;

-- Pick or change your color (onboarding and Edit Profile). If your partner already
-- has that color, the two of you swap, so partners never share one.
create or replace function public.set_my_color(p_color text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public.current_profile_id();
  c public.couples;
  partner uuid;
  old_color text;
begin
  if me is null then raise exception 'not signed in'; end if;
  if not exists (select 1 from public.palette_colors where key = p_color and is_active) then
    raise exception 'unknown color';
  end if;
  select color into old_color from public.profiles where id = me;
  select * into c from public.couples where id = public.active_couple_id(me);
  if c.id is not null then
    partner := case when c.inviter_id = me then c.invited_id else c.inviter_id end;
    update public.profiles set color = old_color where id = partner and color = p_color;
  end if;
  update public.profiles set color = p_color where id = me;
end $$;

-- Send a request. If the caller has an offline partner, pass p_claims_placeholder
-- so accepting turns the invitee into that partner.
create or replace function public.send_pair_request(p_to uuid, p_claims_placeholder uuid default null)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public.current_profile_id();
  active uuid;
  cid uuid;
begin
  if me is null then raise exception 'not signed in'; end if;
  if p_to = me then raise exception 'cannot pair with yourself'; end if;
  if not exists (select 1 from public.profiles where id = p_to and auth_user_id is not null and not archived) then
    raise exception 'recipient not found';
  end if;
  if exists (select 1 from public.blocks where (blocker_id = p_to and blocked_id = me)) then
    raise exception 'recipient not found';   -- don't reveal blocks
  end if;

  active := public.active_couple_id(me);
  if p_claims_placeholder is null then
    if active is not null then raise exception 'already paired'; end if;
  else
    -- must be the caller's own offline partner in their active couple
    if not exists (
      select 1 from public.couples c join public.profiles p on p.id = p_claims_placeholder
      where c.id = active and p.managed_by = me and p_claims_placeholder in (c.inviter_id, c.invited_id)
    ) then raise exception 'not your offline partner'; end if;
  end if;

  if public.active_couple_id(p_to) is not null then raise exception 'recipient already paired'; end if;

  insert into public.couples (inviter_id, invited_id, status, claims_placeholder_id)
  values (me, p_to, 'pending', p_claims_placeholder)
  returning id into cid;
  return cid;
end $$;

create or replace function public.cancel_pair_request(p_couple uuid)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  update public.couples set status = 'cancelled', responded_at = now()
  where id = p_couple and status = 'pending' and inviter_id = public.current_profile_id();
  if not found then raise exception 'no such pending request'; end if;
end $$;

-- Accept or decline. On accept:
--   * same color => the accepter switches unless p_keep_my_color, then the inviter does
--   * claims an offline partner => merge placeholder into the accepter, keep that couple
--   * the two were paired before => reopen the archived couple instead of a new one
-- Returns the id of the couple that is now active (or the declined request).
create or replace function public.respond_pair_request(p_couple uuid, p_accept boolean, p_keep_my_color boolean default false)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public.current_profile_id();
  req public.couples;
  inviter_color text; my_color text;
  target uuid;
begin
  select * into req from public.couples where id = p_couple for update;
  if req.id is null or req.status <> 'pending' or req.invited_id <> me then
    raise exception 'no such pending request';
  end if;

  if not p_accept then
    update public.couples set status = 'declined', responded_at = now() where id = req.id;
    return req.id;
  end if;

  if public.active_couple_id(me) is not null then raise exception 'already paired'; end if;

  -- 1. color clash
  select color into inviter_color from public.profiles where id = req.inviter_id;
  select color into my_color from public.profiles where id = me;
  if inviter_color = my_color then
    if p_keep_my_color then
      update public.profiles set color = public.other_color(my_color) where id = req.inviter_id;
    else
      update public.profiles set color = public.other_color(inviter_color) where id = me;
    end if;
  end if;

  -- 2. claim an offline partner: the existing offline couple becomes ours
  if req.claims_placeholder_id is not null then
    delete from public.couples where id = req.id;              -- the request row itself
    -- placeholder takes the accepter's (possibly just-changed) color
    perform public._merge_placeholder(req.claims_placeholder_id, me);
    return public.active_couple_id(me);
  end if;

  -- 3. reopen an archived couple between the same two people
  select id into target from public.couples
  where status = 'ended'
    and least(inviter_id, invited_id) = least(req.inviter_id, req.invited_id)
    and greatest(inviter_id, invited_id) = greatest(req.inviter_id, req.invited_id)
  order by ended_at desc limit 1;

  if target is not null then
    delete from public.couples where id = req.id;
    update public.couples set status = 'accepted', ended_at = null, responded_at = now() where id = target;
    return target;
  end if;

  -- 4. ordinary accept
  update public.couples set status = 'accepted', responded_at = now() where id = req.id;
  return req.id;
end $$;

-- Unpair (or "Remove Morgan" for an offline partner). History stays, read-only.
create or replace function public.end_couple()
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare cid uuid := public.active_couple_id();
begin
  if cid is null then raise exception 'not paired'; end if;
  update public.couples set status = 'ended', ended_at = now() where id = cid;
end $$;

-- -----------------------------------------------------------------------------
-- 4. Idea RPCs
-- -----------------------------------------------------------------------------

-- "We did this" — either partner, no need to have been scheduled.
create or replace function public.complete_idea(p_idea uuid, p_completed_at timestamptz default now())
returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not public.can_edit_idea(p_idea) then raise exception 'not allowed'; end if;
  update public.ideas
     set status = 'completed', completed_at = p_completed_at, completed_by = public.current_profile_id()
   where id = p_idea and status = 'idea';
end $$;

-- Share one solo idea into the caller's couple (post-pairing checklist, one at a time).
create or replace function public.share_idea_with_partner(p_idea uuid)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare cid uuid := public.active_couple_id();
begin
  if cid is null then raise exception 'not paired'; end if;
  update public.ideas set couple_id = cid
   where id = p_idea and couple_id is null and creator_id = public.current_profile_id();
  if not found then raise exception 'not your solo idea'; end if;
end $$;

-- Publish to the community with a chosen set of review photos (from either partner).
create or replace function public.publish_idea(p_idea uuid, p_photo_ids uuid[] default '{}')
returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not public.can_edit_idea(p_idea) then raise exception 'not allowed'; end if;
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

create or replace function public.unpublish_idea(p_idea uuid)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not public.can_edit_idea(p_idea) then raise exception 'not allowed'; end if;
  update public.ideas set shared_at = null, shared_by = null where id = p_idea;
  delete from public.idea_shared_photos where idea_id = p_idea;
end $$;

-- "Add to my plans" from Discover: copy into the caller's couple (or solo list).
create or replace function public.add_to_my_plans(p_source uuid)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public.current_profile_id();
  new_id uuid;
begin
  insert into public.ideas (creator_id, couple_id, title, description, category, place_name, address, location, origin_idea_id)
  select me, public.active_couple_id(me), s.title, s.description, s.category, s.place_name, s.address, s.location, s.id
  from public.ideas s
  where s.id = p_source and s.shared_at is not null and not public.is_blocked_idea(s.id)
  returning id into new_id;
  if new_id is null then raise exception 'idea not available'; end if;
  return new_id;
end $$;

create or replace function public.record_idea_view(p_idea uuid)
returns void language sql security definer set search_path = public, pg_temp as $$
  insert into public.idea_views (idea_id, viewer_id)
  select p_idea, public.current_profile_id()
  where exists (select 1 from public.ideas where id = p_idea and shared_at is not null)
  on conflict do nothing
$$;

-- Block every member of the couple (or the solo person) behind an idea.
create or replace function public.block_idea_owners(p_idea uuid)
returns void language sql security definer set search_path = public, pg_temp as $$
  insert into public.blocks (blocker_id, blocked_id)
  select public.current_profile_id(), pid
  from unnest(public.idea_participants(p_idea)) as pid
  where pid <> public.current_profile_id()
  on conflict do nothing
$$;

-- -----------------------------------------------------------------------------
-- 5. Derived reads
-- -----------------------------------------------------------------------------

-- Who still owes a review, for ideas the caller can see. Includes offline partners
-- the caller manages, so "Morgan's turn?" can be offered.
create or replace view public.pending_reviews
with (security_invoker = true) as
select i.id as idea_id, pid as reviewer_id, i.completed_at
from public.ideas i
cross join lateral unnest(public.idea_participants(i.id)) as pid
where i.status = 'completed'
  and public.can_edit_idea(i.id)              -- archived couples don't nag
  and pid = any (public.actor_ids())
  and not exists (select 1 from public.reviews r where r.idea_id = i.id and r.author_id = pid);

-- Community numbers for a published idea (shown at the bottom of memory detail
-- and on Discover). Average rating spans the original and every copy of it.
create or replace function public.community_stats(p_idea uuid)
returns table (added_count bigint, completed_count bigint, view_count bigint, avg_rating numeric, rating_count bigint)
language sql stable security definer set search_path = public, pg_temp as $$
  with family as (
    select id from public.ideas where id = p_idea
    union all
    select id from public.ideas where origin_idea_id = p_idea
  )
  select
    (select count(*) from public.ideas where origin_idea_id = p_idea),
    (select count(*) from public.ideas where origin_idea_id = p_idea and status = 'completed'),
    (select count(*) from public.idea_views where idea_id = p_idea),
    (select round(avg(r.rating)::numeric, 1) from public.reviews r where r.idea_id in (select id from family)),
    (select count(*) from public.reviews r where r.idea_id in (select id from family))
  where exists (
    select 1 from public.ideas i where i.id = p_idea
      and (i.shared_at is not null or public.can_edit_idea(i.id))
  )
$$;

-- Discover feed (list + map). Pass p_near for "Nearest" sort and distances.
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
    and not public.is_blocked_idea(i.id)
    and (p_radius_m is null or p_near is null or st_dwithin(i.location, p_near, p_radius_m))
  order by
    case when p_near is not null then st_distance(i.location, p_near) end nulls last,
    i.shared_at desc
  limit p_limit offset p_offset
$$;

-- Lock down: authenticated users may call the RPCs; nobody else.
revoke execute on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated;
revoke execute on function public._merge_placeholder(uuid, uuid) from authenticated;

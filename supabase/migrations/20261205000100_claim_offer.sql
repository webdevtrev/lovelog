-- =============================================================================
-- Love Log — claim offers (#22)
-- =============================================================================
--   1. Someone can ask to pair with a person whose partner is "on this phone".
--      The request is stored as a claim offer on that phone profile. The manager
--      has to confirm "yes, that's them"; confirming moves the phone profile's
--      history to the sender and keeps the same couple.
--   2. Fix: cancelling or declining a claim request broke
--      couple_claim_only_pending, because the claim was never cleared.
--
-- Which way a claim points is read from profiles.managed_by:
--   managed by the inviter  => today's claim, the invited person becomes the profile
--   managed by the invited  => an offer, the inviter becomes the profile
-- =============================================================================

create or replace function public.send_pair_request(p_to uuid, p_claims_placeholder uuid default null)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public.current_profile_id();
  active uuid;
  theirs uuid;
  claim uuid := p_claims_placeholder;
  waiting uuid;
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

  select inviter_id into waiting from public.couples
  where status = 'pending' and me in (inviter_id, invited_id) and p_to in (inviter_id, invited_id);
  if waiting = me then raise exception 'request already sent'; end if;
  if waiting = p_to then raise exception 'they already asked you'; end if;

  theirs := public.active_couple_id(p_to);
  if theirs is not null then
    if p_claims_placeholder is null then
      -- a partner on their phone doesn't close the door: this becomes a claim offer
      select p.id into claim
      from public.couples c join public.profiles p on p.id in (c.inviter_id, c.invited_id)
      where c.id = theirs and p.managed_by = p_to;
    end if;
    if claim is null or p_claims_placeholder is not null then raise exception 'recipient already paired'; end if;
  end if;

  insert into public.couples (inviter_id, invited_id, status, claims_placeholder_id)
  values (me, p_to, 'pending', claim)
  returning id into cid;
  return cid;
end $$;

create or replace function public.cancel_pair_request(p_couple uuid)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  update public.couples set status = 'cancelled', responded_at = now(), claims_placeholder_id = null
  where id = p_couple and status = 'pending' and inviter_id = public.current_profile_id();
  if not found then raise exception 'no such pending request'; end if;
end $$;

-- A phone profile has just been claimed: close every other request that pointed at it.
create or replace function public._close_other_claims(p_placeholder uuid, p_manager uuid)
returns void language sql security definer set search_path = public, pg_temp as $$
  update public.couples
     set status = case when inviter_id = p_manager then 'cancelled' else 'declined' end::public.couple_status,
         responded_at = now(), claims_placeholder_id = null
   where status = 'pending' and claims_placeholder_id = p_placeholder
$$;
revoke execute on function public._close_other_claims(uuid, uuid) from public, anon, authenticated;

-- Accept or decline. On accept:
--   * same color => the accepter switches unless p_keep_my_color, then the inviter does
--   * claims an offline partner => merge placeholder into the accepter, keep that couple
--   * a claim offer, confirmed with p_confirm_offer => merge the accepter's placeholder into
--     the inviter, keep that couple. Without the confirmation it is an ordinary accept, so a
--     build that doesn't know about offers is refused ('already paired') instead of merging.
--   * the two were paired before => reopen the archived couple instead of a new one
-- Returns the id of the couple that is now active (or the declined request).
drop function public.respond_pair_request(uuid, boolean, boolean);

create function public.respond_pair_request(
  p_couple uuid, p_accept boolean, p_keep_my_color boolean default false, p_confirm_offer boolean default false)
returns uuid language plpgsql security definer set search_path = public, pg_temp as $$
declare
  me uuid := public.current_profile_id();
  req public.couples;
  inviter_color text; my_color text;
  is_offer boolean;
  target uuid;
begin
  select * into req from public.couples where id = p_couple for update;
  if req.id is null or req.status <> 'pending' or req.invited_id <> me then
    raise exception 'no such pending request';
  end if;

  if not p_accept then
    update public.couples set status = 'declined', responded_at = now(), claims_placeholder_id = null where id = req.id;
    return req.id;
  end if;

  is_offer := exists (select 1 from public.profiles where id = req.claims_placeholder_id and managed_by = me);

  if p_confirm_offer then
    -- the phone profile must still be my partner: never merge one out of the archive
    if not is_offer or not exists (
      select 1 from public.couples c
      where c.id = public.active_couple_id(me) and req.claims_placeholder_id in (c.inviter_id, c.invited_id)
    ) then raise exception 'not your offline partner'; end if;
    if public.active_couple_id(req.inviter_id) is not null then raise exception 'sender already paired'; end if;
  elsif public.active_couple_id(me) is not null then
    raise exception 'already paired';
  end if;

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

  -- 2. a confirmed offer: the sender takes the phone partner's place in my couple
  if p_confirm_offer then
    delete from public.couples where id = req.id;              -- first, or the pair would be open twice
    perform public._close_other_claims(req.claims_placeholder_id, me);
    perform public._merge_placeholder(req.claims_placeholder_id, req.inviter_id);
    return public.active_couple_id(me);
  end if;

  -- 3. claim an offline partner: the existing offline couple becomes ours
  if req.claims_placeholder_id is not null and not is_offer then
    delete from public.couples where id = req.id;              -- the request row itself
    perform public._close_other_claims(req.claims_placeholder_id, req.inviter_id);
    -- placeholder takes the accepter's (possibly just-changed) color
    perform public._merge_placeholder(req.claims_placeholder_id, me);
    return public.active_couple_id(me);
  end if;

  -- 4. reopen an archived couple between the same two people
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

  -- 5. ordinary accept (an offer whose phone partner has since been removed ends up here)
  update public.couples set status = 'accepted', responded_at = now(), claims_placeholder_id = null where id = req.id;
  return req.id;
end $$;
revoke execute on function public.respond_pair_request(uuid, boolean, boolean, boolean) from public, anon;
grant execute on function public.respond_pair_request(uuid, boolean, boolean, boolean) to authenticated;

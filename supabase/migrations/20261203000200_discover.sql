-- =============================================================================
-- 0009: Discover shows other people's dates, by category; community numbers keep
-- reviews independent.
-- =============================================================================

-- A new argument means a new function: drop the old one so the API can't see two.
drop function public.discover_ideas(extensions.geography, double precision, int, int);

create function public.discover_ideas(
  p_near extensions.geography default null,
  p_radius_m double precision default null,
  p_limit int default 30,
  p_offset int default 0,
  p_category text default null)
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
    -- your own couple's dates (current or past) aren't "other couples' ideas"
    and not coalesce(public.current_profile_id() = any (public.idea_participants(i.id)), false)
    and (p_category is null or i.category = p_category)
    and (p_radius_m is null or p_near is null or st_dwithin(i.location, p_near, p_radius_m))
  order by
    case when p_near is not null then st_distance(i.location, p_near) end nulls last,
    i.shared_at desc, i.id
  limit least(greatest(p_limit, 0), 100) offset greatest(p_offset, 0)
$$;

revoke execute on function public.discover_ideas(extensions.geography, double precision, int, int, text) from public, anon;
grant execute on function public.discover_ideas(extensions.geography, double precision, int, int, text) to authenticated;

-- The average spans both partners' ratings, so a participant who hasn't saved their own review
-- gets no average: it would reveal the other one's.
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
    (select case
       when coalesce(public.current_profile_id() = any (public.idea_participants(p_idea)), false)
            and not public.has_reviewed(p_idea) then null
       else round(avg(r.rating)::numeric, 1) end
     from public.reviews r where r.idea_id in (select id from family)),
    (select count(*) from public.reviews r where r.idea_id in (select id from family))
  where exists (
    select 1 from public.ideas i where i.id = p_idea
      and (i.shared_at is not null or public.can_edit_idea(i.id))
  )
$$;

-- Sharing is always reversible, even after unpairing: anyone who took part may take their date back
-- out of the community. (Everything else about an archived date stays read-only.)
create or replace function public.unpublish_idea(p_idea uuid)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
begin
  if not coalesce(public.current_profile_id() = any (public.idea_participants(p_idea)), false) then
    raise exception 'not allowed';
  end if;
  update public.ideas set shared_at = null, shared_by = null where id = p_idea;
  delete from public.idea_shared_photos where idea_id = p_idea;
end $$;

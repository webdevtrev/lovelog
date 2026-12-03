-- "Sam already reviewed": a participant may learn WHO has reviewed one of their dates, before writing
-- their own review. Only the fact. The rating, words and photos stay behind the "reviews: read" policy.
-- Participants are the solo creator or both members of the couple (archive included); nobody else gets
-- a row, even for a published memory.
create or replace function public.reviewed_by(p_ideas uuid[])
returns table (idea_id uuid, author_id uuid)
language sql stable security definer set search_path = public, pg_temp as $$
  select r.idea_id, r.author_id
  from public.reviews r
  where r.idea_id = any (p_ideas)
    and public.current_profile_id() = any (public.idea_participants(r.idea_id))
    and r.author_id = any (public.idea_participants(r.idea_id))
$$;

revoke execute on function public.reviewed_by(uuid[]) from public, anon;
grant execute on function public.reviewed_by(uuid[]) to authenticated;

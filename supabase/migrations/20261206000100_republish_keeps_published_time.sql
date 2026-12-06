-- Changing the photos on a date that is already published (calling publish_idea again) no longer
-- resets when it was published or who published it, so it keeps its place in Discover's "Newest".
-- Same function as 20261202000700_schema_gaps.sql except for the one update statement.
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

  update public.ideas
     set shared_at = coalesce(shared_at, now()), shared_by = coalesce(shared_by, public.current_profile_id())
   where id = p_idea and status = 'completed';
  if not found then raise exception 'only lived dates can be published'; end if;

  delete from public.idea_shared_photos where idea_id = p_idea;
  insert into public.idea_shared_photos (idea_id, photo_id, position)
  select p_idea, pid, ord - 1 from unnest(p_photo_ids) with ordinality as t(pid, ord);
end $$;

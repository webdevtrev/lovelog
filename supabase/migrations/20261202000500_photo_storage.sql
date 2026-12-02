-- =============================================================================
-- Love Log — review photo storage + cleanup
-- =============================================================================
-- Bucket:  review-photos (private). Files are JPEGs compressed on device.
-- Path:    <author_profile_id>/<review_id>/<uuid>.jpg
--          review_photos.storage_path holds exactly this object name.
--
-- Upload flow (iOS):
--   1. save the review row  2. upload each file to its path
--   3. insert review_photos rows with the same paths
--
-- Who can read a file: whoever can read its review_photos row. That reuses
-- every rule already in place — your own photos, your partner's once you've
-- reviewed, published picks for the community (not blocked, not hidden),
-- and admins for published picks.
--
-- Cleanup: nothing deletes files from the client. Deleted photo rows (direct
-- or cascaded) are queued by 0004's trigger; uploads that never got a row are
-- swept after 24h. The purge-photos Edge Function drains the queue on a schedule.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Bucket
-- -----------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('review-photos', 'review-photos', false, 5242880, array['image/jpeg'])
on conflict (id) do update
  set public = excluded.public,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

comment on column public.review_photos.storage_path is
  'Object name inside the review-photos bucket: <author_profile_id>/<review_id>/<uuid>.jpg';

-- -----------------------------------------------------------------------------
-- 2. review_photos rows must point at their own review's folder
-- -----------------------------------------------------------------------------
create or replace function public.review_photo_path_ok(p_review uuid, p_path text)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (
    select 1 from public.reviews r
    where r.id = p_review
      and r.author_id = any (public.actor_ids())
      and public.can_edit_idea(r.idea_id)
      and p_path ~ ('^' || r.author_id || '/' || r.id || '/[0-9a-fA-F-]{36}\.jpe?g$')
  )
$$;

drop policy "review photos: write" on public.review_photos;

create policy "review photos: add" on public.review_photos for insert to authenticated
  with check (public.review_photo_path_ok(review_id, storage_path));

create policy "review photos: reorder" on public.review_photos for update to authenticated
  using (exists (select 1 from public.reviews r
                 where r.id = review_id and r.author_id = any (public.actor_ids())));

create policy "review photos: remove" on public.review_photos for delete to authenticated
  using (exists (select 1 from public.reviews r
                 where r.id = review_id and r.author_id = any (public.actor_ids())
                   and public.can_edit_idea(r.idea_id)));

-- -----------------------------------------------------------------------------
-- 3. storage.objects policies
-- -----------------------------------------------------------------------------
-- Upload: into your own (or your offline partner's) review folder, for a review
-- you can still edit (not an archived couple).
create or replace function public.can_upload_review_photo(p_name text)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
  select exists (
    select 1 from public.reviews r
    where r.id::text = split_part(p_name, '/', 2)
      and r.author_id::text = split_part(p_name, '/', 1)
      and r.author_id = any (public.actor_ids())
      and public.can_edit_idea(r.idea_id)
  )
  and p_name ~ '^[0-9a-fA-F-]{36}/[0-9a-fA-F-]{36}/[0-9a-fA-F-]{36}\.jpe?g$'
$$;

create policy "review-photos: upload" on storage.objects for insert to authenticated
  with check (bucket_id = 'review-photos' and public.can_upload_review_photo(name));

-- Read: mirrors review_photos visibility (its RLS runs as the caller here).
-- Owners can also read their just-uploaded file before the row exists.
create policy "review-photos: read" on storage.objects for select to authenticated
  using (
    bucket_id = 'review-photos'
    and (
      exists (select 1 from public.review_photos rp where rp.storage_path = name)
      or public.can_upload_review_photo(name)
    )
  );

-- No update/delete policies: files are immutable for clients; cleanup is server-side.

-- -----------------------------------------------------------------------------
-- 4. Purge queue: claim / complete (service role only, used by purge-photos)
-- -----------------------------------------------------------------------------
alter table public.storage_purge_queue
  add column claimed_at timestamptz,
  add column attempts   integer not null default 0;

-- Sweep orphans, then hand out a batch. A claimed path that isn't completed
-- within 15 minutes (function crashed, storage error) is handed out again.
create or replace function public.claim_photo_purge_batch(p_limit int default 500)
returns setof text language plpgsql security definer set search_path = public, pg_temp as $$
begin
  -- uploads that never got a review_photos row (app killed mid-save, failed insert)
  insert into public.storage_purge_queue (storage_path)
  select o.name from storage.objects o
  where o.bucket_id = 'review-photos'
    and o.created_at < now() - interval '24 hours'
    and not exists (select 1 from public.review_photos rp where rp.storage_path = o.name)
  on conflict do nothing;

  return query
  update public.storage_purge_queue q
     set claimed_at = now(), attempts = q.attempts + 1
   where q.storage_path in (
     select storage_path from public.storage_purge_queue
     where claimed_at is null or claimed_at < now() - interval '15 minutes'
     order by queued_at
     limit p_limit
     for update skip locked)
  returning q.storage_path;
end $$;

-- Called with the paths the Storage API confirmed removed.
create or replace function public.complete_photo_purge(p_paths text[])
returns integer language sql security definer set search_path = public, pg_temp as $$
  with done as (
    delete from public.storage_purge_queue where storage_path = any (p_paths) returning 1
  ) select count(*)::int from done
$$;

revoke execute on function public.claim_photo_purge_batch(int), public.complete_photo_purge(text[])
  from public, anon, authenticated;
grant execute on function public.claim_photo_purge_batch(int), public.complete_photo_purge(text[])
  to service_role;

revoke execute on function public.review_photo_path_ok(uuid, text), public.can_upload_review_photo(text) from public, anon;
grant execute on function public.review_photo_path_ok(uuid, text), public.can_upload_review_photo(text) to authenticated;

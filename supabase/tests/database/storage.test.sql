begin;
create extension if not exists pgtap with schema extensions;
select * from no_plan();

-- ---------------------------------------------------------------------------
-- shared helpers (this block is identical in every test file; rolled back at the end)
--   tests.u(n)                       deterministic uuid, so fixtures read as u(1), u(2) ...
--   tests.mk_user(n, handle, color)  auth user + real profile, id = u(n)
--   tests.mk_couple(n, a, b, status) couple u(n) between u(a) and u(b)
--   tests.as_user(uuid) / as_anon() / as_service() / as_owner()   switch role like a request would
--   tests.affected(sql)              rows touched by a statement, as the current role
--   tests.fails(sql)                 true if the statement raises anything
-- ---------------------------------------------------------------------------
create schema tests;
grant usage on schema tests to anon, authenticated, service_role;

create function tests.u(n int) returns uuid language sql immutable as $$
  select ('00000000-0000-4000-8000-' || lpad(to_hex(n), 12, '0'))::uuid $$;

create function tests.mk_user(n int, p_handle text, p_color text default 'rose') returns void language sql as $$
  insert into auth.users (id, instance_id, aud, role, email)
  values (tests.u(n), '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', n || '@x.test');
  insert into public.profiles (id, auth_user_id, name, handle, color, onboarding_step)
  values (tests.u(n), tests.u(n), initcap(p_handle), p_handle, p_color, 'done');
$$;

create function tests.mk_couple(n int, a int, b int, p_status text default 'accepted') returns void language sql as $$
  insert into public.couples (id, inviter_id, invited_id, status, responded_at, ended_at)
  values (tests.u(n), tests.u(a), tests.u(b), p_status::public.couple_status, now(),
          case when p_status = 'ended' then now() end);
$$;

create function tests.as_user(p_id uuid) returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', json_build_object('sub', p_id, 'role', 'authenticated')::text, true);
  execute 'set local role authenticated';
end $$;
create function tests.as_anon() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  execute 'set local role anon';
end $$;
create function tests.as_service() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  execute 'set local role service_role';
end $$;
create function tests.as_owner() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

create function tests.affected(p_sql text) returns int language plpgsql as $$
declare n int;
begin execute p_sql; get diagnostics n = row_count; return n; end $$;

create function tests.fails(p_sql text) returns boolean language plpgsql as $$
begin execute p_sql; return false; exception when others then return true; end $$;

grant execute on all functions in schema tests to anon, authenticated, service_role;
-- ---------------------------------------------------------------------------

-- fixtures ------------------------------------------------------------------
select tests.mk_user(1, 'riley', 'rose'); select tests.mk_user(2, 'sam',  'teal');
select tests.mk_user(3, 'xena',  'teal'); select tests.mk_user(4, 'ann',  'rose');
select tests.mk_user(5, 'bob',   'teal');
select tests.mk_couple(20, 1, 2); select tests.mk_couple(21, 4, 5, 'ended');
insert into public.ideas (id, creator_id, couple_id, title, status, completed_at) values
  (tests.u(100), tests.u(1), tests.u(20), 'Lived date',    'completed', now()),
  (tests.u(101), tests.u(4), tests.u(21), 'Archived date', 'completed', now());
insert into public.reviews (id, idea_id, author_id, entered_by_id, rating) values
  (tests.u(200), tests.u(100), tests.u(1), tests.u(1), 5),
  (tests.u(202), tests.u(101), tests.u(4), tests.u(4), 5);

-- the bucket ----------------------------------------------------------------
select is((select public from storage.buckets where id = 'review-photos'), false, 'the bucket is private');
select is((select file_size_limit from storage.buckets where id = 'review-photos'), 5242880::bigint, 'with a 5 MB limit');
select is((select allowed_mime_types from storage.buckets where id = 'review-photos'), array['image/jpeg'], 'JPEG only');

-- uploading -----------------------------------------------------------------
select tests.as_user(tests.u(1));
select lives_ok($$insert into storage.objects (bucket_id, name) values ('review-photos', tests.u(1) || '/' || tests.u(200) || '/' || tests.u(900) || '.jpg')$$,
  'upload into your own review folder');
select ok(tests.fails($$insert into storage.objects (bucket_id, name) values ('review-photos', tests.u(2) || '/' || tests.u(200) || '/' || tests.u(901) || '.jpg')$$), 'not into your partner''s folder');
select ok(tests.fails($$insert into storage.objects (bucket_id, name) values ('review-photos', tests.u(1) || '/' || tests.u(999) || '/' || tests.u(902) || '.jpg')$$), 'not into a review that does not exist');
select ok(tests.fails($$insert into storage.objects (bucket_id, name) values ('review-photos', tests.u(1) || '/' || tests.u(200) || '/photo.png')$$), 'not with another name or type');
select ok(tests.fails($$insert into storage.objects (bucket_id, name) values ('other-bucket', tests.u(1) || '/' || tests.u(200) || '/' || tests.u(903) || '.jpg')$$), 'not into another bucket');
select tests.as_user(tests.u(3));
select ok(tests.fails($$insert into storage.objects (bucket_id, name) values ('review-photos', tests.u(1) || '/' || tests.u(200) || '/' || tests.u(904) || '.jpg')$$), 'a stranger cannot upload to your review');
select tests.as_user(tests.u(4));
select ok(tests.fails($$insert into storage.objects (bucket_id, name) values ('review-photos', tests.u(4) || '/' || tests.u(202) || '/' || tests.u(905) || '.jpg')$$), 'nobody can add photos to an archived date');

-- review_photos rows --------------------------------------------------------
select tests.as_user(tests.u(1));
select lives_ok($$insert into public.review_photos (review_id, storage_path) values (tests.u(200), tests.u(1) || '/' || tests.u(200) || '/' || tests.u(900) || '.jpg')$$, 'a row for your own upload');
select ok(tests.fails($$insert into public.review_photos (review_id, storage_path) values (tests.u(200), tests.u(2) || '/' || tests.u(200) || '/' || tests.u(910) || '.jpg')$$), 'the path must match the review''s author');
select ok(tests.fails($$insert into public.review_photos (review_id, storage_path) values (tests.u(200), 'anything/at/all.jpg')$$), 'and its shape');
select ok(tests.fails($$insert into public.review_photos (review_id, storage_path) values (tests.u(202), tests.u(4) || '/' || tests.u(202) || '/' || tests.u(911) || '.jpg')$$), 'not for someone else''s review');
select is(tests.affected($$update public.review_photos set position = 2 where review_id = tests.u(200)$$), 1, 'you can reorder your photos');

-- who can read a file -------------------------------------------------------
select tests.as_user(tests.u(1));
select is((select count(*) from storage.objects where bucket_id = 'review-photos'), 1::bigint, 'you read your own file');
select tests.as_user(tests.u(2));
select is((select count(*) from storage.objects where bucket_id = 'review-photos'), 0::bigint, 'your partner cannot until they have reviewed');
select tests.as_owner();
insert into public.reviews (idea_id, author_id, entered_by_id, rating) values (tests.u(100), tests.u(2), tests.u(2), 4);
select tests.as_user(tests.u(2));
select is((select count(*) from storage.objects where bucket_id = 'review-photos'), 1::bigint, 'and can once they have');
select tests.as_user(tests.u(3));
select is((select count(*) from storage.objects where bucket_id = 'review-photos'), 0::bigint, 'a stranger cannot');
select tests.as_owner();
update public.ideas set shared_at = now(), shared_by = tests.u(1) where id = tests.u(100);
insert into public.idea_shared_photos (idea_id, photo_id) select tests.u(100), id from public.review_photos where review_id = tests.u(200);
select tests.as_user(tests.u(3));
select is((select count(*) from storage.objects where bucket_id = 'review-photos'), 1::bigint, 'a stranger can once it is published');
select tests.as_owner();
insert into public.blocks (blocker_id, blocked_id) values (tests.u(3), tests.u(1));
select tests.as_user(tests.u(3));
select is((select count(*) from storage.objects where bucket_id = 'review-photos'), 0::bigint, 'unless they blocked the owners');
select tests.as_user(tests.u(1));
select is(tests.affected($$update storage.objects set name = name || 'x' where bucket_id = 'review-photos'$$), 0, 'files cannot be renamed by clients');
select ok(tests.fails($$delete from storage.objects where bucket_id = 'review-photos'$$), 'or deleted by clients (Storage refuses direct deletes)');

-- deleting rows queues the files --------------------------------------------
select tests.as_owner();
delete from public.blocks;
select tests.as_user(tests.u(1));
select is(tests.affected($$delete from public.review_photos where review_id = tests.u(200)$$), 1, 'you can remove a photo');
select tests.as_owner();
select is((select count(*) from public.storage_purge_queue where storage_path like tests.u(1) || '/%'), 1::bigint, 'its file is queued for the purge job');

-- purge job -----------------------------------------------------------------
insert into storage.objects (bucket_id, name, created_at) values
  ('review-photos', tests.u(1) || '/' || tests.u(200) || '/' || tests.u(920) || '.jpg', now() - interval '25 hours'),   -- orphan, old
  ('review-photos', tests.u(1) || '/' || tests.u(200) || '/' || tests.u(921) || '.jpg', now());                         -- orphan, fresh
select tests.as_user(tests.u(1));
select ok(tests.fails($$select * from public.claim_photo_purge_batch(10)$$), 'signed-in users cannot run the purge');
select tests.as_anon();
select ok(tests.fails($$select * from public.claim_photo_purge_batch(10)$$), 'neither can anon');
select tests.as_service();
select is((select count(*) from public.claim_photo_purge_batch(10)), 2::bigint, 'the service claims the queued file and the day-old orphan');
select is((select count(*) from public.claim_photo_purge_batch(10)), 0::bigint, 'claimed paths are not handed out twice');
select is(public.complete_photo_purge(array[tests.u(1) || '/' || tests.u(200) || '/' || tests.u(920) || '.jpg']), 1, 'completing removes it from the queue');
select tests.as_owner();
select is((select count(*) from public.storage_purge_queue), 1::bigint, 'the other is still waiting');
select is((select count(*) from public.storage_purge_queue where storage_path like '%' || tests.u(921) || '%'), 0::bigint, 'and the fresh orphan was left alone');

select * from finish();
rollback;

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
select tests.mk_user(5, 'bob',   'teal'); select tests.mk_user(6, 'olly', 'rose');
select tests.mk_user(9, 'quin',  'rose'); select tests.mk_user(10, 'jan', 'rose');
select tests.mk_user(11, 'kay',  'teal'); select tests.mk_user(12, 'noprofile_user', 'rose');
delete from public.profiles where id = tests.u(12);           -- an auth user who never made a profile
insert into public.profiles (id, managed_by, name, color, onboarding_step) values (tests.u(7), tests.u(6), 'Morgan', 'teal', 'done');
select tests.mk_couple(20, 1, 2);                              -- A: riley + sam
select tests.mk_couple(22, 6, 7);                              -- C: olly + Morgan
select tests.mk_couple(30, 4, 5, 'pending');                   -- D: ann's requests
select tests.mk_couple(31, 4, 9, 'declined');
select tests.mk_couple(32, 10, 11, 'ended');                   -- E: archive with a real partner

insert into public.ideas (id, creator_id, couple_id, title, status, completed_at, shared_at, shared_by) values
  (tests.u(100), tests.u(1), tests.u(20), 'Shared memory',   'completed', now(), null, null),
  (tests.u(101), tests.u(1), null,        'Riley solo plan', 'idea',      null,  null, null),
  (tests.u(102), tests.u(1), null,        'Riley published', 'completed', now(), now(), tests.u(1)),
  (tests.u(104), tests.u(3), null,        'Xena published',  'completed', now(), now(), tests.u(3)),
  (tests.u(110), tests.u(6), tests.u(22), 'Phone date',      'completed', now(), null, null),
  (tests.u(120), tests.u(10), tests.u(32), 'Archived date',  'completed', now(), null, null);
insert into public.ideas (id, creator_id, title, origin_idea_id) values (tests.u(103), tests.u(3), 'Xena copied Riley', tests.u(102));
insert into public.reviews (id, idea_id, author_id, entered_by_id, rating) values
  (tests.u(200), tests.u(100), tests.u(1), tests.u(1), 5), (tests.u(201), tests.u(100), tests.u(2), tests.u(2), 4),
  (tests.u(210), tests.u(110), tests.u(6), tests.u(6), 5), (tests.u(211), tests.u(110), tests.u(7), tests.u(6), 4);
insert into public.review_photos (review_id, storage_path) values
  (tests.u(200), 'riley/photo'), (tests.u(201), 'sam/photo'), (tests.u(210), 'olly/photo');
insert into public.blocks (blocker_id, blocked_id) values (tests.u(1), tests.u(3));
insert into public.reports (idea_id, reporter_id, reason) values (tests.u(104), tests.u(1), 'spam');
insert into public.idea_views (idea_id, viewer_id) values (tests.u(104), tests.u(1));
insert into public.admins (profile_id) values (tests.u(1));

-- not signed in -------------------------------------------------------------
select tests.as_user(tests.u(12));
select throws_ok($$select public.delete_my_account()$$, 'P0001', 'not signed in', 'needs a profile to delete');
select tests.as_anon();
select ok(tests.fails($$select public.delete_my_account()$$), 'anon cannot delete accounts');

-- A. Riley deletes; Sam still has an account --------------------------------
select tests.as_user(tests.u(1));
select lives_ok($$select public.delete_my_account()$$, 'Riley deletes their account');
select tests.as_owner();
select is((select count(*) from auth.users where id = tests.u(1)), 0::bigint, 'the login is gone');
select is((select status::text from public.couples where id = tests.u(20)), 'ended', 'the couple is archived');
select is((select count(*) from public.ideas where id = tests.u(100)), 1::bigint, 'the shared memory stays');
select is((select count(*) from public.reviews where idea_id = tests.u(100)), 2::bigint, 'with both reviews');
select is((select count(*) from public.review_photos where review_id in (tests.u(200), tests.u(201))), 2::bigint, 'and both people''s photos');
select is((select count(*) from public.storage_purge_queue), 0::bigint, 'nothing is queued for deletion yet');
select is((select name from public.profiles where id = tests.u(1)), 'Riley', 'the tombstone keeps the name');
select is((select handle from public.profiles where id = tests.u(1)), null, 'but not the handle');
select is((select auth_user_id from public.profiles where id = tests.u(1)), null, 'or the account link');
select isnt((select deleted_at from public.profiles where id = tests.u(1)), null, 'and is marked deleted');
select is((select count(*) from public.ideas where id = tests.u(101)), 0::bigint, 'solo ideas are deleted');
select is((select count(*) from public.ideas where id = tests.u(102)), 0::bigint, 'including solo published ones');
select is((select origin_idea_id from public.ideas where id = tests.u(103)), null, 'a copy someone else made survives, detached');
select is((select count(*) from public.blocks where blocker_id = tests.u(1)), 0::bigint, 'blocks are gone');
select is((select count(*) from public.reports where reporter_id = tests.u(1)), 0::bigint, 'reports are gone');
select is((select count(*) from public.idea_views where viewer_id = tests.u(1)), 0::bigint, 'views are gone');
select is((select count(*) from public.admins where profile_id = tests.u(1)), 0::bigint, 'admin rights are gone');
select tests.as_user(tests.u(2));
select is((select name from public.profiles where id = tests.u(1)), 'Riley', 'Sam can still see who Riley was');
select is((select count(*) from public.reviews where idea_id = tests.u(100)), 2::bigint, 'Sam still reads both reviews');
select tests.as_user(tests.u(3));
select is((select count(*) from public.profiles where id = tests.u(1)), 0::bigint, 'a stranger cannot see the tombstone');
select is((select count(*) from public.search_profiles('ri')), 0::bigint, 'nor find it');
select throws_ok($$select public.send_pair_request(tests.u(1))$$, 'P0001', 'recipient not found', 'nor pair with it');

-- B. Sam, the last account, deletes -----------------------------------------
select tests.as_user(tests.u(2));
select lives_ok($$select public.delete_my_account()$$, 'Sam deletes too');
select tests.as_owner();
select is((select count(*) from public.couples where id = tests.u(20)), 0::bigint, 'the couple is deleted');
select is((select count(*) from public.ideas where id = tests.u(100)), 0::bigint, 'and its memories');
select is((select count(*) from public.reviews where idea_id = tests.u(100)), 0::bigint, 'and reviews');
select is((select count(*) from public.profiles where id in (tests.u(1), tests.u(2))), 0::bigint, 'and both profiles, tombstone included');
select is((select count(*) from public.storage_purge_queue where storage_path in ('riley/photo', 'sam/photo')), 2::bigint, 'the photo files are queued for removal');

-- C. phone-only partner -----------------------------------------------------
select tests.as_user(tests.u(6));
select lives_ok($$select public.delete_my_account()$$, 'Olly deletes');
select tests.as_owner();
select is((select count(*) from public.couples where id = tests.u(22)), 0::bigint, 'the couple is deleted');
select is((select count(*) from public.ideas where id = tests.u(110)), 0::bigint, 'with its memories');
select is((select count(*) from public.profiles where id in (tests.u(6), tests.u(7))), 0::bigint, 'and the phone-only partner goes too');
select is((select count(*) from public.storage_purge_queue where storage_path = 'olly/photo'), 1::bigint, 'photos are queued');

-- D. open and declined requests ---------------------------------------------
select tests.as_user(tests.u(4));
select lives_ok($$select public.delete_my_account()$$, 'Ann deletes');
select tests.as_owner();
select is((select count(*) from public.couples where id in (tests.u(30), tests.u(31))), 0::bigint, 'her requests vanish');
select is((select count(*) from public.profiles where id = tests.u(5)), 1::bigint, 'the people she asked are untouched');

-- E. an archive with a real partner -----------------------------------------
select tests.as_user(tests.u(10));
select lives_ok($$select public.delete_my_account()$$, 'Jan deletes');
select tests.as_owner();
select is((select status::text from public.couples where id = tests.u(32)), 'ended', 'the archive stays');
select is((select count(*) from public.ideas where id = tests.u(120)), 1::bigint, 'Kay keeps the memory');
select is((select deleted_at is not null from public.profiles where id = tests.u(10)), true, 'Jan is a tombstone');
select tests.as_user(tests.u(11));
select is((select count(*) from public.ideas where id = tests.u(120)), 1::bigint, 'and can still read it');

select * from finish();
rollback;

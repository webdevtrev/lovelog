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
select tests.mk_user(3, 'xena',  'teal'); select tests.mk_user(4, 'yan',  'rose');
select tests.mk_user(5, 'zed',   'teal'); select tests.mk_user(6, 'admin', 'rose');
select tests.mk_couple(20, 1, 2);
insert into public.admins (profile_id) values (tests.u(6));
insert into public.ideas (id, creator_id, couple_id, title, status, completed_at, shared_at, shared_by) values
  (tests.u(100), tests.u(1), tests.u(20), 'Heavily reported', 'completed', now(), now(), tests.u(1)),
  (tests.u(101), tests.u(1), tests.u(20), 'Once reported',    'completed', now(), now(), tests.u(1)),
  (tests.u(102), tests.u(1), tests.u(20), 'Clean',            'completed', now(), now(), tests.u(1)),
  (tests.u(103), tests.u(1), tests.u(20), 'Not yet shared',   'completed', now(), null,  null);
insert into public.reviews (id, idea_id, author_id, entered_by_id, rating) values
  (tests.u(200), tests.u(100), tests.u(1), tests.u(1), 5), (tests.u(201), tests.u(101), tests.u(1), tests.u(1), 5);
insert into public.review_photos (id, review_id, storage_path, shareable) values
  (tests.u(300), tests.u(200), 'p/1', true), (tests.u(301), tests.u(201), 'p/2', true);
insert into public.idea_shared_photos (idea_id, photo_id) values (tests.u(100), tests.u(300)), (tests.u(101), tests.u(301));
insert into public.reports (idea_id, reporter_id, reason, note) values
  (tests.u(100), tests.u(3), 'spam', 'ad'), (tests.u(100), tests.u(4), 'unsafe', null), (tests.u(100), tests.u(5), 'spam', null),
  (tests.u(101), tests.u(3), 'other', 'meh');

-- only admins ---------------------------------------------------------------
select tests.as_user(tests.u(3));
select is(public.is_admin(), false, 'a normal person is not an admin');
select throws_ok($$select * from public.admin_report_queue()$$, 'P0001', 'admins only', 'queue is admin-only');
select throws_ok($$select public.admin_moderate_idea(tests.u(100), 'remove')$$, 'P0001', 'admins only', 'moderating is admin-only');
select throws_ok($$select public.admin_set_suspended(tests.u(1), true)$$, 'P0001', 'admins only', 'suspending is admin-only');
select throws_ok($$select * from public.admin_purge_backlog()$$, 'P0001', 'admins only', 'the purge backlog is admin-only');
select is((select count(*) from public.moderation_actions), 0::bigint, 'the action log is unreadable');
select is((select count(*) from public.app_settings), 0::bigint, 'and so are settings');
select ok(tests.fails($$select * from public.admins$$), 'and the admin list is not readable at all');
select tests.as_anon();
select ok(tests.fails($$select * from public.admin_report_queue()$$), 'anon cannot call admin RPCs');

-- the queue -----------------------------------------------------------------
select tests.as_user(tests.u(6));
select is(public.is_admin(), true, 'the admin is an admin');
select is((select count(*) from public.admin_report_queue()), 2::bigint, 'two ideas have open reports');
select is((select idea_id from public.admin_report_queue() limit 1), tests.u(100), 'auto-hidden ideas come first');
select is((select report_count from public.admin_report_queue() limit 1), 3::bigint, 'with their report count');
select isnt((select hidden_at from public.admin_report_queue() limit 1), null, 'and show they are hidden');
select is((select array_length(notes, 1) from public.admin_report_queue() limit 1), 1, 'notes skip empty ones');
select is((select count(*) from public.admin_report_queue('actioned')), 0::bigint, 'nothing actioned yet');
select cmp_ok((select count(*) from public.reports), '>=', 4::bigint, 'the admin can read every report');
select cmp_ok((select count(*) from public.app_settings), '>=', 1::bigint, 'and the settings');
select throws_ok($$select public.admin_moderate_idea(tests.u(100), 'explode')$$, 'P0001', 'unknown action explode', 'unknown actions are refused');

-- restore -------------------------------------------------------------------
select lives_ok($$select public.admin_moderate_idea(tests.u(100), 'restore', 'false alarm')$$, 'restore');
select tests.as_owner();
select is((select hidden_at from public.ideas where id = tests.u(100)), null, 'it is visible again');
select is((select count(*) from public.reports where idea_id = tests.u(100) and status = 'dismissed'), 3::bigint, 'its reports are dismissed');
select is((select count(*) from public.moderation_actions where action = 'restore_idea' and admin_id = tests.u(6) and note = 'false alarm'), 1::bigint, 'and the action is logged with who and why');
select tests.as_user(tests.u(3));
select is((select count(*) from public.discover_ideas()), 3::bigint, 'it is back in Discover');

-- remove --------------------------------------------------------------------
select tests.as_user(tests.u(6));
select lives_ok($$select public.admin_moderate_idea(tests.u(101), 'remove', 'spam')$$, 'remove');
select tests.as_owner();
select is((select shared_at from public.ideas where id = tests.u(101)), null, 'it is unpublished');
select isnt((select hidden_at from public.ideas where id = tests.u(101)), null, 'and stays hidden');
select is((select count(*) from public.idea_shared_photos where idea_id = tests.u(101)), 0::bigint, 'its shared photos are detached');
select is((select status::text from public.reports where idea_id = tests.u(101)), 'actioned', 'the reports are actioned');
select tests.as_user(tests.u(1));
select is((select count(*) from public.ideas where id = tests.u(101)), 1::bigint, 'the couple still has their memory');
select throws_ok($$select public.publish_idea(tests.u(101))$$, 'P0001', 'this date was removed from the community', 'but cannot publish it again');

-- suspension ----------------------------------------------------------------
select tests.as_user(tests.u(6));
select lives_ok($$select public.admin_set_suspended(tests.u(1), true, 'repeat spam')$$, 'suspend Riley');
select tests.as_owner();
select isnt((select suspended_at from public.profiles where id = tests.u(1)), null, 'they are marked');
select is((select hidden_reason from public.ideas where id = tests.u(102)), 'owner suspended', 'what they shared leaves the community');
select tests.as_user(tests.u(1));
select throws_ok($$select public.publish_idea(tests.u(103))$$, 'P0001', 'publishing is turned off for this account', 'they cannot publish');
select tests.as_user(tests.u(6));
select lives_ok($$select public.admin_set_suspended(tests.u(1), false, 'appeal ok')$$, 'unsuspend');
select tests.as_user(tests.u(1));
select lives_ok($$select public.publish_idea(tests.u(103))$$, 'they can publish again');
select tests.as_owner();
select is((select hidden_at from public.ideas where id = tests.u(102)), null, 'and what they shared returns');
select is((select count(*) from public.moderation_actions where action in ('suspend_user', 'unsuspend_user')), 2::bigint, 'both are logged');

-- purge backlog -------------------------------------------------------------
insert into public.storage_purge_queue (storage_path, attempts) values ('a/1', 0), ('a/2', 5);
select tests.as_user(tests.u(6));
select is((select queued from public.admin_purge_backlog()), 2::bigint, 'backlog: queued');
select is((select stuck from public.admin_purge_backlog()), 1::bigint, 'backlog: stuck after repeated attempts');

select * from finish();
rollback;

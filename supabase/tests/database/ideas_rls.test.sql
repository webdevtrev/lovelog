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
insert into public.profiles (id, managed_by, name, color, onboarding_step) values (tests.u(7), tests.u(6), 'Morgan', 'teal', 'done');
select tests.mk_couple(20, 1, 2);              -- riley + sam
select tests.mk_couple(21, 4, 5, 'ended');     -- archive
select tests.mk_couple(22, 6, 7);              -- olly + Morgan (on olly's phone)

insert into public.ideas (id, creator_id, couple_id, title, status, completed_at, shared_at, shared_by) values
  (tests.u(100), tests.u(1), null,          'Riley solo',        'idea', null, null, null),
  (tests.u(101), tests.u(1), tests.u(20),   'Riley for two',     'idea', null, null, null),
  (tests.u(102), tests.u(2), tests.u(20),   'Sam for two',       'idea', null, null, null),
  (tests.u(103), tests.u(4), tests.u(21),   'Archived idea',     'idea', null, null, null),
  (tests.u(104), tests.u(1), tests.u(20),   'Published memory',  'completed', now(), now(), tests.u(1)),
  (tests.u(105), tests.u(3), null,          'Xena solo',         'idea', null, null, null),
  (tests.u(106), tests.u(1), tests.u(20),   'Disposable plan',   'idea', null, null, null);

-- who can read what ---------------------------------------------------------
select tests.as_user(tests.u(1));
select is((select count(*) from public.ideas where id = tests.u(100)), 1::bigint, 'you read your solo idea');
select tests.as_user(tests.u(2));
select is((select count(*) from public.ideas where id = tests.u(100)), 0::bigint, 'a partner does not see your solo ideas');
select is((select count(*) from public.ideas where id = tests.u(101)), 1::bigint, 'but sees the couple''s ideas');
select tests.as_user(tests.u(3));
select is((select count(*) from public.ideas where id = tests.u(100)), 0::bigint, 'a stranger does not see solo ideas');
select is((select count(*) from public.ideas where id = tests.u(101)), 0::bigint, 'or a couple''s unpublished ideas');
select is((select count(*) from public.ideas where id = tests.u(104)), 1::bigint, 'but does see a published one');

-- inserting -----------------------------------------------------------------
select tests.as_user(tests.u(1));
select lives_ok($$insert into public.ideas (creator_id, title) values (tests.u(1), 'solo')$$, 'create a solo idea');
select lives_ok($$insert into public.ideas (creator_id, couple_id, title) values (tests.u(1), tests.u(20), 'for two')$$, 'create a couple idea');
select ok(tests.fails($$insert into public.ideas (creator_id, couple_id, title) values (tests.u(1), tests.u(21), 'sneaky')$$), 'not into a couple you are not in');
select ok(tests.fails($$insert into public.ideas (creator_id, couple_id, title) values (tests.u(1), tests.u(22), 'sneaky')$$), 'nor someone else''s couple');
select ok(tests.fails($$insert into public.ideas (creator_id, couple_id, title) values (tests.u(2), tests.u(20), 'as sam')$$), 'cannot create as your partner');
select ok(tests.fails($$insert into public.ideas (creator_id, title, status, completed_at) values (tests.u(1), 'done', 'completed', now())$$), 'cannot create an already-lived idea');
select ok(tests.fails($$insert into public.ideas (creator_id, title, status, completed_at, shared_at, shared_by) values (tests.u(1), 'pub', 'completed', now(), now(), tests.u(1))$$), 'cannot create a published idea');
select ok(tests.fails($$insert into public.ideas (creator_id, title, origin_idea_id) values (tests.u(1), 'copy', tests.u(104))$$), 'copies only come from add_to_my_plans');
select tests.as_user(tests.u(3));
select ok(tests.fails($$insert into public.ideas (creator_id, couple_id, title) values (tests.u(3), tests.u(20), 'intruder')$$), 'a stranger cannot add to your couple');
select tests.as_user(tests.u(6));
select lives_ok($$insert into public.ideas (creator_id, couple_id, title) values (tests.u(7), tests.u(22), 'for Morgan''s side')$$, 'you can create an idea as your phone-only partner');
select ok(tests.fails($$insert into public.ideas (creator_id, title) values (tests.u(7), 'solo as Morgan')$$), 'but not a solo one');

-- editing -------------------------------------------------------------------
select tests.as_user(tests.u(2));
select is(tests.affected($$update public.ideas set title = 'renamed' where id = tests.u(101)$$), 1, 'either partner edits a couple idea');
select is(tests.affected($$update public.ideas set scheduled_at = now() + interval '1 day' where id = tests.u(101)$$), 1, 'and schedules it');
select is(tests.affected($$update public.ideas set title = 'mine now' where id = tests.u(100)$$), 0, 'but not your solo idea');
select tests.as_user(tests.u(3));
select is(tests.affected($$update public.ideas set title = 'hacked' where id = tests.u(101)$$), 0, 'a stranger cannot edit');
select tests.as_user(tests.u(1));
select ok(tests.fails($$update public.ideas set status = 'completed', completed_at = now() where id = tests.u(101)$$), 'status changes only through complete_idea');
select ok(tests.fails($$update public.ideas set shared_at = now() where id = tests.u(101)$$), 'publishing only through publish_idea');
select ok(not has_column_privilege('authenticated', 'public.ideas', 'creator_id', 'update'), 'creator is not editable');
select ok(not has_column_privilege('authenticated', 'public.ideas', 'couple_id', 'update'), 'couple is not editable (use share_idea_with_partner)');

-- complete_idea -------------------------------------------------------------
select tests.as_user(tests.u(2));
select lives_ok($$select public.complete_idea(tests.u(101))$$, 'the partner who did not create it can complete it');
select tests.as_owner();
select is((select completed_by from public.ideas where id = tests.u(101)), tests.u(2), 'completed_by records who tapped it');
select is((select status::text from public.ideas where id = tests.u(101)), 'completed', 'status is completed');
select tests.as_user(tests.u(1));
select lives_ok($$select public.complete_idea(tests.u(101), '2020-01-01')$$, 'completing again is harmless');
select tests.as_owner();
select cmp_ok((select completed_at from public.ideas where id = tests.u(101)), '>', '2021-01-01'::timestamptz, 'and does not rewrite the date');
select tests.as_user(tests.u(1));
select lives_ok($$select public.complete_idea(tests.u(102), '2020-05-05')$$, 'a past date can be given');
select tests.as_owner();
select is((select completed_at from public.ideas where id = tests.u(102)), '2020-05-05'::timestamptz, 'and is stored');
select tests.as_user(tests.u(1));
select throws_ok($$select public.complete_idea(tests.u(105))$$, 'P0001', 'not allowed', 'not someone else''s solo idea');
select tests.as_user(tests.u(3));
select throws_ok($$select public.complete_idea(tests.u(106))$$, 'P0001', 'not allowed', 'not a couple''s idea you are not in');

-- share_idea_with_partner ---------------------------------------------------
select tests.as_user(tests.u(1));
select lives_ok($$select public.share_idea_with_partner(tests.u(100))$$, 'move a solo idea into the couple');
select tests.as_user(tests.u(2));
select is((select count(*) from public.ideas where id = tests.u(100)), 1::bigint, 'the partner can now see it');
select tests.as_user(tests.u(1));
select throws_ok($$select public.share_idea_with_partner(tests.u(100))$$, 'P0001', 'not your solo idea', 'already shared');
select throws_ok($$select public.share_idea_with_partner(tests.u(105))$$, 'P0001', 'not your solo idea', 'not someone else''s');
select tests.as_user(tests.u(3));
select throws_ok($$select public.share_idea_with_partner(tests.u(105))$$, 'P0001', 'not paired', 'needs a partner');

-- deleting ------------------------------------------------------------------
select tests.as_user(tests.u(2));
select is(tests.affected($$delete from public.ideas where id = tests.u(106)$$), 1, 'either partner can delete a plan');
select tests.as_user(tests.u(1));
select is(tests.affected($$delete from public.ideas where id = tests.u(104)$$), 0, 'a published memory must be unpublished first');
select tests.as_user(tests.u(3));
select is(tests.affected($$delete from public.ideas where id = tests.u(102)$$), 0, 'a stranger cannot delete');

-- the archive is read-only --------------------------------------------------
select tests.as_user(tests.u(5));
select is((select count(*) from public.ideas where id = tests.u(103)), 1::bigint, 'either ex can read the archive');
select is(tests.affected($$update public.ideas set title = 'rewrite history' where id = tests.u(103)$$), 0, 'but not edit it');
select is(tests.affected($$delete from public.ideas where id = tests.u(103)$$), 0, 'or delete');
select throws_ok($$select public.complete_idea(tests.u(103))$$, 'P0001', 'not allowed', 'or complete');
select ok(tests.fails($$insert into public.ideas (creator_id, couple_id, title) values (tests.u(5), tests.u(21), 'new')$$), 'or add to it');

select * from finish();
rollback;

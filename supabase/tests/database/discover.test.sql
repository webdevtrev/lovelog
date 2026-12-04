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
select tests.mk_user(1, 'riley', 'rose'); select tests.mk_user(2, 'sam', 'teal');
select tests.mk_user(3, 'xena', 'teal');
select tests.mk_couple(20, 1, 2);
insert into public.ideas (id, creator_id, couple_id, title, category, status, completed_at, shared_at, shared_by) values
  (tests.u(100), tests.u(1), tests.u(20), 'Couple dinner', 'dinner',   'completed', now(), now() - interval '2 days', tests.u(1)),
  (tests.u(101), tests.u(3), null,        'Stranger walk', 'outdoors', 'completed', now(), now() - interval '1 day',  tests.u(3)),
  (tests.u(102), tests.u(3), null,        'Stranger meal', 'dinner',   'completed', now(), now(),                     tests.u(3));
insert into public.reviews (id, idea_id, author_id, entered_by_id, rating) values
  (tests.u(200), tests.u(100), tests.u(2), tests.u(2), 2);

-- Discover shows other people's dates, and can be narrowed to a category ------
select tests.as_user(tests.u(1));
select results_eq($$select idea_id from public.discover_ideas()$$, $$values (tests.u(102)), (tests.u(101))$$,
  'my own couple''s dates are not in my Discover');
select results_eq($$select idea_id from public.discover_ideas(p_category => 'dinner')$$, $$values (tests.u(102))$$, 'category filter');
select results_eq($$select idea_id from public.discover_ideas(p_category => 'dinner', p_limit => 1, p_offset => 1)$$,
  $$select null::uuid where false$$, 'paging counts only the filtered rows');
select tests.as_user(tests.u(3));
select results_eq($$select idea_id from public.discover_ideas()$$, $$values (tests.u(100))$$, 'a stranger sees the couple''s date');
select tests.as_owner();
select is((select count(*) from pg_proc where proname = 'discover_ideas' and pronamespace = 'public'::regnamespace), 1::bigint,
  'there is one discover_ideas, so the API can pick it');
select tests.as_anon();
select throws_ok($$select public.discover_ideas()$$, '42501', null, 'anon cannot browse');

-- community numbers never reveal a partner's rating before I've written mine ---
select tests.as_user(tests.u(1));
select is((select avg_rating from public.community_stats(tests.u(100))), null, 'no average while I owe a review');
select tests.as_user(tests.u(3));
select is((select avg_rating from public.community_stats(tests.u(100))), 2.0::numeric, 'strangers see the average');
select tests.as_user(tests.u(1));
insert into public.reviews (id, idea_id, author_id, entered_by_id, rating) values (tests.u(201), tests.u(100), tests.u(1), tests.u(1), 4);
select is((select avg_rating from public.community_stats(tests.u(100))), 3.0::numeric, 'once mine is saved, I see it');

-- sharing stays reversible after unpairing -----------------------------------
select tests.as_user(tests.u(3));
select throws_ok($$select public.unpublish_idea(tests.u(100))$$, 'P0001', 'not allowed', 'a stranger cannot unpublish');
select tests.as_owner();
update public.couples set status = 'ended', ended_at = now() where id = tests.u(20);
select tests.as_user(tests.u(2));
select lives_ok($$select public.unpublish_idea(tests.u(100))$$, 'either former partner can take it back');
select tests.as_owner();
select is((select shared_at from public.ideas where id = tests.u(100)), null, 'and it leaves the community');

select * from finish();
rollback;

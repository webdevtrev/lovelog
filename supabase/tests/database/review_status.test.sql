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
  (tests.u(100), tests.u(1), tests.u(20), 'Published, Sam reviewed', 'completed', now(), now(), tests.u(1)),
  (tests.u(101), tests.u(1), tests.u(20), 'Nobody reviewed',         'completed', now(), null, null),
  (tests.u(102), tests.u(4), tests.u(21), 'Archived',                'completed', now(), null, null),
  (tests.u(103), tests.u(6), tests.u(22), 'Morgan reviewed',         'completed', now(), null, null);
insert into public.reviews (idea_id, author_id, entered_by_id, rating, body) values
  (tests.u(100), tests.u(2), tests.u(2), 2, 'secret words'),
  (tests.u(102), tests.u(5), tests.u(5), 4, null),
  (tests.u(103), tests.u(7), tests.u(6), 5, null);

select tests.as_user(tests.u(1));
select is((select count(*) from public.reviews where idea_id = tests.u(100)), 0::bigint, 'the review itself stays hidden until you save yours');
select results_eq($$select idea_id, author_id from public.reviewed_by(array[tests.u(100), tests.u(101)])$$,
                  $$values (tests.u(100), tests.u(2))$$, 'but you can learn that your partner has reviewed');
select is((select array_agg(k order by k) from (select jsonb_object_keys(to_jsonb(r)) as k from public.reviewed_by(array[tests.u(100)]) r) keys),
          array['author_id', 'idea_id'], 'and nothing else: no rating, no words');
select is((select count(*) from public.reviewed_by(array[tests.u(102), tests.u(103)])), 0::bigint, 'never for other couples');

select tests.as_user(tests.u(3));
select is((select count(*) from public.reviewed_by(array[tests.u(100)])), 0::bigint, 'a stranger learns nothing, even about a published memory');

select tests.as_user(tests.u(4));
select is((select count(*) from public.reviewed_by(array[tests.u(102)])), 1::bigint, 'the archive still answers its two members');
select tests.as_user(tests.u(6));
select is((select author_id from public.reviewed_by(array[tests.u(103)])), tests.u(7), 'a partner on this phone counts');

select tests.as_anon();
select ok(tests.fails($$select * from public.reviewed_by(array[tests.u(100)])$$), 'signed out cannot call it');

select tests.as_owner();
select * from finish();
rollback;

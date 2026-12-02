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
select tests.mk_couple(20, 1, 2); select tests.mk_couple(21, 4, 5, 'ended'); select tests.mk_couple(22, 6, 7);
insert into public.ideas (id, creator_id, couple_id, title, status, completed_at) values
  (tests.u(100), tests.u(1), tests.u(20), 'Lived date',     'completed', now()),
  (tests.u(101), tests.u(1), tests.u(20), 'Still a plan',   'idea',      null),
  (tests.u(102), tests.u(4), tests.u(21), 'Archived date',  'completed', now()),
  (tests.u(103), tests.u(6), tests.u(22), 'Phone date',     'completed', now());

-- pending_reviews -----------------------------------------------------------
select tests.as_user(tests.u(1));
select is((select count(*) from public.pending_reviews where idea_id = tests.u(100) and reviewer_id = tests.u(1)), 1::bigint, 'you owe a review of a lived date');
select is((select count(*) from public.pending_reviews where idea_id = tests.u(100) and reviewer_id = tests.u(2)), 0::bigint, 'and only you: your partner''s debt is not yours');
select is((select count(*) from public.pending_reviews where idea_id = tests.u(101)), 0::bigint, 'a plan owes nothing');
select tests.as_user(tests.u(4));
select is((select count(*) from public.pending_reviews where idea_id = tests.u(102)), 0::bigint, 'the archive does not nag');
select tests.as_user(tests.u(6));
select is((select count(*) from public.pending_reviews where idea_id = tests.u(103)), 2::bigint, 'with a phone-only partner you owe a review for both of you');
select tests.as_user(tests.u(3));
select is((select count(*) from public.pending_reviews), 0::bigint, 'a stranger owes nothing');

-- the four reviewed / not-reviewed combinations -----------------------------
select tests.as_user(tests.u(1));
select is((select count(*) from public.reviews where idea_id = tests.u(100)), 0::bigint, 'nobody has reviewed: nothing to see');
select lives_ok($$insert into public.reviews (idea_id, author_id, entered_by_id, rating, body) values (tests.u(100), tests.u(1), tests.u(1), 5, 'lovely')$$, 'Riley saves a review');
select is((select count(*) from public.reviews where idea_id = tests.u(100)), 1::bigint, 'Riley reviewed, Sam did not: Riley sees only their own');
select is((select count(*) from public.pending_reviews where idea_id = tests.u(100) and reviewer_id = tests.u(1)), 0::bigint, 'and no longer owes one');
select tests.as_user(tests.u(2));
select is((select count(*) from public.reviews where idea_id = tests.u(100)), 0::bigint, 'Sam has not reviewed: Riley''s review stays hidden');
select lives_ok($$insert into public.reviews (idea_id, author_id, entered_by_id, rating) values (tests.u(100), tests.u(2), tests.u(2), 3)$$, 'Sam saves a review');
select is((select count(*) from public.reviews where idea_id = tests.u(100)), 2::bigint, 'both reviewed: Sam sees both');
select tests.as_user(tests.u(1));
select is((select count(*) from public.reviews where idea_id = tests.u(100)), 2::bigint, 'and so does Riley');
select is((select rating from public.reviews where idea_id = tests.u(100) and author_id = tests.u(2)), 3::smallint, 'each rating stays separate');
select is(tests.affected($$delete from public.reviews where idea_id = tests.u(100) and author_id = tests.u(1)$$), 1, 'Riley deletes their review');
select is((select count(*) from public.reviews where idea_id = tests.u(100)), 0::bigint, 'Sam reviewed, Riley did not: Riley no longer sees Sam''s');
select tests.as_user(tests.u(2));
select is((select count(*) from public.reviews where idea_id = tests.u(100)), 1::bigint, 'Sam sees only their own again');
select tests.as_user(tests.u(3));
select is((select count(*) from public.reviews), 0::bigint, 'a stranger never reads reviews');
select tests.as_user(tests.u(1));
select lives_ok($$insert into public.reviews (idea_id, author_id, entered_by_id, rating) values (tests.u(100), tests.u(1), tests.u(1), 4)$$, 'Riley can review again');

-- what a review insert must satisfy -----------------------------------------
select ok(tests.fails($$insert into public.reviews (idea_id, author_id, entered_by_id, rating) values (tests.u(100), tests.u(1), tests.u(1), 2)$$), 'one review per person per date');
select ok(tests.fails($$insert into public.reviews (idea_id, author_id, entered_by_id, rating) values (tests.u(101), tests.u(1), tests.u(1), 5)$$), 'not for a date that has not happened');
select ok(tests.fails($$insert into public.reviews (idea_id, author_id, entered_by_id, rating) values (tests.u(100), tests.u(2), tests.u(1), 5)$$), 'not as your real partner');
select tests.as_user(tests.u(3));
select ok(tests.fails($$insert into public.reviews (idea_id, author_id, entered_by_id, rating) values (tests.u(100), tests.u(3), tests.u(3), 5)$$), 'a stranger cannot review your date');
select tests.as_user(tests.u(5));
select ok(tests.fails($$insert into public.reviews (idea_id, author_id, entered_by_id, rating) values (tests.u(102), tests.u(5), tests.u(5), 5)$$), 'nor can anyone review into the archive');
select tests.as_user(tests.u(2));
select ok(tests.fails($$insert into public.reviews (idea_id, author_id, entered_by_id, rating) values (tests.u(101), tests.u(2), tests.u(2), 7)$$), 'ratings are 1 to 5');

-- editing -------------------------------------------------------------------
select tests.as_user(tests.u(1));
select is(tests.affected($$update public.reviews set rating = 2, body = 'changed my mind' where idea_id = tests.u(100) and author_id = tests.u(1)$$), 1, 'edit your own review');
select is(tests.affected($$update public.reviews set rating = 1 where idea_id = tests.u(100) and author_id = tests.u(2)$$), 0, 'never your partner''s');
select ok(tests.fails($$update public.reviews set body = repeat('x', 2001) where idea_id = tests.u(100) and author_id = tests.u(1)$$), 'length limit');
select ok(not has_column_privilege('authenticated', 'public.reviews', 'author_id', 'update'), 'authorship cannot be edited');
select ok(not has_column_privilege('authenticated', 'public.reviews', 'idea_id', 'update'), 'nor which date it is about');

-- reviewing as the partner on this phone ------------------------------------
select tests.as_user(tests.u(6));
select lives_ok($$insert into public.reviews (idea_id, author_id, entered_by_id, rating) values (tests.u(103), tests.u(7), tests.u(6), 4)$$, 'write Morgan''s review on your phone');
select is((select count(*) from public.pending_reviews where idea_id = tests.u(103)), 1::bigint, 'only your own remains owed');
select lives_ok($$insert into public.reviews (idea_id, author_id, entered_by_id, rating) values (tests.u(103), tests.u(6), tests.u(6), 5)$$, 'then your own');
select is((select count(*) from public.reviews where idea_id = tests.u(103)), 2::bigint, 'you can read both');
select tests.as_owner();
select is((select entered_by_id from public.reviews where idea_id = tests.u(103) and author_id = tests.u(7)), tests.u(6), 'it records whose phone it was written on');
select tests.as_user(tests.u(3));
select ok(tests.fails($$insert into public.reviews (idea_id, author_id, entered_by_id, rating) values (tests.u(103), tests.u(7), tests.u(3), 1)$$), 'a stranger cannot write as Morgan');

select * from finish();
rollback;

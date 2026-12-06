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
select tests.mk_user(5, 'zed',   'teal');
select tests.mk_couple(20, 1, 2);
insert into public.ideas (id, creator_id, couple_id, title, status, completed_at, place_name, location) values
  (tests.u(100), tests.u(1), tests.u(20), 'Near date',    'completed', now(), 'Near place',
     extensions.st_setsrid(extensions.st_makepoint(0, 0), 4326)::extensions.geography),
  (tests.u(101), tests.u(1), tests.u(20), 'Far date',     'completed', now(), 'Far place',
     extensions.st_setsrid(extensions.st_makepoint(1, 1), 4326)::extensions.geography),
  (tests.u(102), tests.u(1), tests.u(20), 'Just a plan',  'idea', null, null, null);
insert into public.reviews (id, idea_id, author_id, entered_by_id, rating) values
  (tests.u(200), tests.u(100), tests.u(1), tests.u(1), 5),
  (tests.u(201), tests.u(100), tests.u(2), tests.u(2), 3),
  (tests.u(202), tests.u(101), tests.u(1), tests.u(1), 4);
insert into public.review_photos (id, review_id, storage_path, shareable) values
  (tests.u(300), tests.u(200), 'r/1', false),
  (tests.u(301), tests.u(201), 's/1', true),
  (tests.u(302), tests.u(202), 'r/2', false);

-- publishing ----------------------------------------------------------------
select tests.as_user(tests.u(1));
select throws_ok($$select public.publish_idea(tests.u(102))$$, 'P0001', 'only lived dates can be published', 'a plan cannot be published');
select throws_ok($$select public.publish_idea(tests.u(100), array[tests.u(302)])$$, 'P0001', 'photo does not belong to this date', 'photos must belong to the date');
select tests.as_user(tests.u(3));
select throws_ok($$select public.publish_idea(tests.u(100))$$, 'P0001', 'not allowed', 'a stranger cannot publish your date');
select tests.as_user(tests.u(1));
select lives_ok($$select public.publish_idea(tests.u(100), array[tests.u(300)])$$, 'publish with one of your photos');
select lives_ok($$select public.publish_idea(tests.u(101))$$, 'publish another with no photos');
select tests.as_owner();
select is((select shared_by from public.ideas where id = tests.u(100)), tests.u(1), 'it records who shared it');

-- changing the photos of a published date keeps when (and by whom) it was published
update public.ideas set shared_at = now() - interval '5 days' where id = tests.u(100);
select tests.as_user(tests.u(1));
select lives_ok($$select public.publish_idea(tests.u(100), '{}')$$, 'photos can be changed on a published date');
select tests.as_owner();
select is((select shared_at from public.ideas where id = tests.u(100)), now() - interval '5 days', 'the published time is kept');
select is((select shared_by from public.ideas where id = tests.u(100)), tests.u(1), 'and so is who shared it');
select is((select count(*) from public.idea_shared_photos where idea_id = tests.u(100)), 0::bigint, 'the photo list was replaced');
select tests.as_user(tests.u(1));
select lives_ok($$select public.publish_idea(tests.u(100), array[tests.u(300)])$$, 'and put back');
select tests.as_owner();

-- what a stranger can and cannot see ---------------------------------------
select tests.as_user(tests.u(3));
select is((select count(*) from public.discover_ideas()), 2::bigint, 'Discover lists both published dates');
select is((select count(*) from public.ideas where id = tests.u(100)), 1::bigint, 'the idea is readable');
select is((select count(*) from public.ideas where id = tests.u(102)), 0::bigint, 'the unpublished plan is not');
select is((select count(*) from public.reviews), 0::bigint, 'reviews are never readable by other couples');
select is((select count(*) from public.review_photos where id = tests.u(300)), 1::bigint, 'a published photo is visible');
select is((select count(*) from public.review_photos where id = tests.u(301)), 0::bigint, 'an unpublished one is not');
select is((select count(*) from public.idea_shared_photos where idea_id = tests.u(100)), 1::bigint, 'the published photo list is visible');

-- nearest + radius ----------------------------------------------------------
select is((select idea_id from public.discover_ideas(extensions.st_setsrid(extensions.st_makepoint(0, 0), 4326)::extensions.geography) limit 1),
          tests.u(100), 'nearest first');
select is((select distance_m from public.discover_ideas(extensions.st_setsrid(extensions.st_makepoint(0, 0), 4326)::extensions.geography) limit 1),
          0::double precision, 'with its distance');
select is((select count(*) from public.discover_ideas(extensions.st_setsrid(extensions.st_makepoint(0, 0), 4326)::extensions.geography, 50000)), 1::bigint,
  'a radius leaves out the far one');
select is((select count(*) from public.discover_ideas(extensions.st_setsrid(extensions.st_makepoint(0, 0), 4326)::extensions.geography, 500000)), 2::bigint,
  'and a wide one keeps both');
select is((select count(*) from public.discover_ideas(null, null, 1, 0)), 1::bigint, 'paging: first page');
select is((select count(*) from public.discover_ideas(null, null, 1, 1)), 1::bigint, 'paging: second page');
select is((select count(*) from public.discover_ideas(null, null, 1, 2)), 0::bigint, 'paging: past the end');

-- views, stats, copying -----------------------------------------------------
select lives_ok($$select public.record_idea_view(tests.u(100))$$, 'record a view');
select lives_ok($$select public.record_idea_view(tests.u(100))$$, 'twice');
select lives_ok($$select public.record_idea_view(tests.u(102))$$, 'a view of something unpublished is quietly ignored');
select is((select view_count from public.community_stats(tests.u(100))), 1::bigint, 'views count unique people');
select is((select count(*) from public.idea_views where idea_id = tests.u(102)), 0::bigint, 'nothing recorded for the plan');
select is((select count(*) from public.community_stats(tests.u(102))), 0::bigint, 'no stats for what you cannot see');
select throws_ok($$select public.add_to_my_plans(tests.u(102))$$, 'P0001', 'idea not available', 'you cannot copy an unpublished idea');
select lives_ok($$select public.add_to_my_plans(tests.u(100))$$, 'add a community idea to your plans');
select tests.as_owner();
select is((select count(*) from public.ideas where creator_id = tests.u(3) and origin_idea_id = tests.u(100) and couple_id is null and status = 'idea'), 1::bigint,
  'a solo planned copy that remembers where it came from');
select is((select count(*) from public.reviews where idea_id in (select id from public.ideas where creator_id = tests.u(3))), 0::bigint, 'no reviews or photos come along');
select tests.as_user(tests.u(3));
select is((select added_count from public.community_stats(tests.u(100))), 1::bigint, 'added count');
select is((select completed_count from public.community_stats(tests.u(100))), 0::bigint, 'nobody has done the copy yet');
select tests.affected($$select public.complete_idea((select id from public.ideas where creator_id = tests.u(3) and origin_idea_id = tests.u(100)))$$);
select lives_ok($$insert into public.reviews (idea_id, author_id, entered_by_id, rating)
                  select id, tests.u(3), tests.u(3), 4 from public.ideas where creator_id = tests.u(3) and origin_idea_id = tests.u(100)$$, 'they review their copy');
select is((select completed_count from public.community_stats(tests.u(100))), 1::bigint, 'completed count');
select is((select avg_rating from public.community_stats(tests.u(100))), 4.0::numeric, 'average spans the original and its copies (5, 3 and 4)');
select is((select rating_count from public.community_stats(tests.u(100))), 3::bigint, 'from three ratings');

-- reports and the auto-hide threshold ---------------------------------------
select lives_ok($$insert into public.reports (idea_id, reporter_id, reason) values (tests.u(100), tests.u(3), 'spam')$$, 'report a published idea');
select ok(tests.fails($$insert into public.reports (idea_id, reporter_id, reason) values (tests.u(100), tests.u(3), 'spam')$$), 'one report per person per idea');
select ok(tests.fails($$insert into public.reports (idea_id, reporter_id, reason) values (tests.u(102), tests.u(3), 'spam')$$), 'cannot report what is not published');
select ok(tests.fails($$insert into public.reports (idea_id, reporter_id, reason) values (tests.u(100), tests.u(4), 'spam')$$), 'cannot report as someone else');
select is((select count(*) from public.reports), 1::bigint, 'you see only your own reports');

-- block (as yan), unblock, then yan reports too -----------------------------
select tests.as_user(tests.u(4));
select lives_ok($$insert into public.reports (idea_id, reporter_id, reason, note) values (tests.u(100), tests.u(4), 'unsafe', 'not ok')$$, 'a second person reports');
select lives_ok($$select public.block_idea_owners(tests.u(100))$$, 'block the people behind an idea');
select is((select count(*) from public.blocks), 2::bigint, 'both of them are blocked');
select is((select count(*) from public.discover_ideas()), 0::bigint, 'their ideas vanish from Discover');
select is((select count(*) from public.ideas where id = tests.u(100)), 0::bigint, 'from detail');
select is((select count(*) from public.review_photos where id = tests.u(300)), 0::bigint, 'and their photos');
select throws_ok($$select public.add_to_my_plans(tests.u(100))$$, 'P0001', 'idea not available', 'and cannot be copied');
select ok(tests.fails($$insert into public.reports (idea_id, reporter_id, reason) values (tests.u(101), tests.u(4), 'spam')$$), 'a blocked idea cannot be reported');
select lives_ok($$delete from public.blocks$$, 'unblock');
select is((select count(*) from public.discover_ideas()), 2::bigint, 'and they come back');
select tests.as_user(tests.u(1));
select is((select count(*) from public.blocks), 0::bigint, 'blocks are private to the blocker');

select tests.as_owner();
select is((select hidden_at from public.ideas where id = tests.u(100)), null, 'two reports do not hide it');
select tests.as_user(tests.u(5));
select lives_ok($$insert into public.reports (idea_id, reporter_id, reason) values (tests.u(100), tests.u(5), 'harassment')$$, 'a third person reports');
select tests.as_owner();
select isnt((select hidden_at from public.ideas where id = tests.u(100)), null, 'three different reporters hide it');
select is((select hidden_reason from public.ideas where id = tests.u(100)), 'auto: 3 reports', 'with the reason recorded');
select is((select count(*) from public.moderation_actions where idea_id = tests.u(100) and action = 'auto_hide'), 1::bigint, 'and it is logged');
select tests.as_user(tests.u(3));
select is((select count(*) from public.discover_ideas()), 1::bigint, 'it leaves Discover');
select throws_ok($$select public.add_to_my_plans(tests.u(100))$$, 'P0001', 'idea not available', 'and cannot be copied');
select tests.as_user(tests.u(1));
select is((select count(*) from public.ideas where id = tests.u(100)), 1::bigint, 'the couple still sees their own memory');

-- unpublishing --------------------------------------------------------------
select tests.as_user(tests.u(3));
select throws_ok($$select public.unpublish_idea(tests.u(101))$$, 'P0001', 'not allowed', 'a stranger cannot unpublish');
select tests.as_user(tests.u(2));
select lives_ok($$select public.unpublish_idea(tests.u(101))$$, 'either partner can unpublish');
select tests.as_owner();
select is((select shared_at from public.ideas where id = tests.u(101)), null, 'it is no longer shared');
select tests.as_user(tests.u(3));
select is((select count(*) from public.discover_ideas()), 0::bigint, 'and gone from Discover');

select * from finish();
rollback;

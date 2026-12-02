-- P0.4 schema gaps: private ideas, search_profiles, handle_available, apple_tokens,
-- one-active-couple guard, leftover privileges, reversible suspension, discover cap,
-- photo cap and per-photo publish consent.
begin;
create extension if not exists pgtap with schema extensions;
select plan(75);

-- ---------------------------------------------------------------------------
-- helpers (rolled back with the transaction)
-- ---------------------------------------------------------------------------
create schema tests;
grant usage on schema tests to anon, authenticated, service_role;

create function tests.mk_user(p_id uuid, p_handle text, p_name text, p_color text default 'rose')
returns void language sql as $$
  insert into auth.users (id, instance_id, aud, role, email)
  values (p_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', p_id::text || '@x.test');
  insert into public.profiles (id, auth_user_id, name, handle, color, onboarding_step)
  values (p_id, p_id, p_name, p_handle, p_color, 'done');
$$;

-- rows touched by a statement, run as whoever is current
create function tests.affected(p_sql text) returns int language plpgsql as $$
declare n int;
begin execute p_sql; get diagnostics n = row_count; return n; end $$;
grant execute on function tests.affected(text) to anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- fixtures (as postgres)
--   riley 01 (rose) + sam 02 (teal): paired, couple c1
--   stranger 03, ann 04, bob 05, cam 06, dan 07, admin 08, tok 09 (auth user, no profile)
-- ---------------------------------------------------------------------------
select tests.mk_user('00000000-0000-4000-8000-000000000001', 'riley',    'Riley',    'rose');
select tests.mk_user('00000000-0000-4000-8000-000000000002', 'sam',      'Sam',      'teal');
select tests.mk_user('00000000-0000-4000-8000-000000000003', 'stranger', 'Stranger', 'rose');
select tests.mk_user('00000000-0000-4000-8000-000000000004', 'ann',      'Ann',      'rose');
select tests.mk_user('00000000-0000-4000-8000-000000000005', 'bob',      'Bob',      'teal');
select tests.mk_user('00000000-0000-4000-8000-000000000006', 'cam',      'Cam',      'rose');
select tests.mk_user('00000000-0000-4000-8000-000000000007', 'dan',      'Dan',      'rose');
select tests.mk_user('00000000-0000-4000-8000-000000000008', 'admin',    'Admin',    'rose');
select tests.mk_user('00000000-0000-4000-8000-00000000000a', 'zok',      'Zed Ok',   'rose');
select tests.mk_user('00000000-0000-4000-8000-00000000000b', 'zsus',     'Zed Sus',  'rose');
select tests.mk_user('00000000-0000-4000-8000-00000000000c', 'zarc',     'Zed Arc',  'rose');
select tests.mk_user('00000000-0000-4000-8000-00000000000d', 'zblk',     'Zed Blk',  'rose');
select tests.mk_user(gen_random_uuid(), 'bulk' || lpad(n::text, 2, '0'), 'Bulk ' || n) from generate_series(1, 12) n;
insert into auth.users (id, instance_id, aud, role, email)
values ('00000000-0000-4000-8000-000000000009', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'tok@x.test');

update public.profiles set suspended_at = now() where handle = 'zsus';
update public.profiles set archived = true       where handle = 'zarc';
insert into public.blocks (blocker_id, blocked_id)
values ('00000000-0000-4000-8000-00000000000d', '00000000-0000-4000-8000-000000000001');
insert into public.admins (profile_id) values ('00000000-0000-4000-8000-000000000008');

insert into public.couples (id, inviter_id, invited_id, status, responded_at)
values ('00000000-0000-4000-8000-0000000000c1', '00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000002', 'accepted', now());

-- private ideas P1, P2 (Riley's surprise dates)
insert into public.ideas (id, creator_id, couple_id, title, visibility) values
  ('00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-0000000000c1', 'Surprise dinner',  'private'),
  ('00000000-0000-4000-8000-0000000000a2', '00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-0000000000c1', 'Surprise weekend', 'private');

-- ===========================================================================
-- A. private ideas stay hidden from the partner until completed (option A)
-- ===========================================================================
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}';

select is((select count(*) from public.ideas where id = '00000000-0000-4000-8000-0000000000a1'), 0::bigint,
  'partner cannot read a private idea');
select is(tests.affected($$update public.ideas set title = 'hijack' where id = '00000000-0000-4000-8000-0000000000a1'$$), 0,
  'partner cannot edit a private idea');
select is(tests.affected($$delete from public.ideas where id = '00000000-0000-4000-8000-0000000000a1'$$), 0,
  'partner cannot delete a private idea');
select throws_ok($$select public.complete_idea('00000000-0000-4000-8000-0000000000a1')$$, 'P0001', 'not allowed',
  'partner cannot complete a private idea');

reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000001","role":"authenticated"}';

select is((select count(*) from public.ideas where id = '00000000-0000-4000-8000-0000000000a1'), 1::bigint,
  'creator reads their private idea');
select lives_ok($$select public.complete_idea('00000000-0000-4000-8000-0000000000a1')$$,
  'creator completes a private idea');
select is((select visibility::text from public.ideas where id = '00000000-0000-4000-8000-0000000000a1'), 'shared',
  'completing reveals the idea');
select is(tests.affected($$update public.ideas set visibility = 'shared' where id = '00000000-0000-4000-8000-0000000000a2'$$), 1,
  'creator can reveal a private idea early');

reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}';

select is((select count(*) from public.ideas where id = '00000000-0000-4000-8000-0000000000a1'), 1::bigint,
  'partner sees the idea once completed');
select is((select count(*) from public.pending_reviews
           where idea_id = '00000000-0000-4000-8000-0000000000a1' and reviewer_id = '00000000-0000-4000-8000-000000000002'), 1::bigint,
  'partner now owes a review');
select is((select count(*) from public.ideas where id = '00000000-0000-4000-8000-0000000000a2'), 1::bigint,
  'partner sees an idea once it is revealed');

reset role;
select throws_ok($$update public.ideas set visibility = 'private' where id = '00000000-0000-4000-8000-0000000000a1'$$, '23514',
  null, 'a lived idea cannot go back to private');

-- ===========================================================================
-- B. handle_available
-- ===========================================================================
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000001","role":"authenticated"}';

select is(public.handle_available('fresh.handle'), true,  'unused handle is available');
select is(public.handle_available('sam'),          false, 'taken handle is not available');
select is(public.handle_available('SAM'),          false, 'taken handle is case-insensitive');
select is(public.handle_available('riley'),        true,  'your own current handle is available to you');
select is(public.handle_available('a'),            false, 'too short');
select is(public.handle_available('bad handle!'),  false, 'bad characters');
select is(public.handle_available(repeat('x', 31)), false, 'too long');
select is(public.handle_available(null),           false, 'null');

reset role;
set local role anon;
select throws_ok($$select public.handle_available('zz')$$, '42501', null, 'anon cannot call handle_available');

-- ===========================================================================
-- C. search_profiles
-- ===========================================================================
reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000001","role":"authenticated"}';

select results_eq($$select handle from public.search_profiles('sa')$$, $$values ('sam'::text)$$, 'prefix match on handle');
select results_eq($$select handle from public.search_profiles('@SA')$$, $$values ('sam'::text)$$, 'leading @ and case ignored');
select is_empty($$select * from public.search_profiles('s')$$, 'one character returns nothing');
select is_empty($$select * from public.search_profiles('ri')$$, 'you are not in your own results');
select is_empty($$select * from public.search_profiles('s_')$$, 'underscore is not a wildcard');
select is_empty($$select * from public.search_profiles('%%')$$, 'percent is not a wildcard');
select is_empty($$select * from public.search_profiles('zs')$$, 'suspended people are hidden');
select is_empty($$select * from public.search_profiles('za')$$, 'archived people are hidden');
select is_empty($$select * from public.search_profiles('zb')$$, 'people who blocked you are hidden');
select results_eq($$select handle from public.search_profiles('zo')$$, $$values ('zok'::text)$$, 'a normal profile is found');
select is((select count(*) from public.search_profiles('bulk')), 10::bigint, 'results are capped at 10');

reset role;
set local role anon;
select throws_ok($$select * from public.search_profiles('sa')$$, '42501', null, 'anon cannot call search_profiles');

-- ===========================================================================
-- D. apple_tokens is service-only
-- ===========================================================================
reset role;
select ok((select relrowsecurity from pg_class where oid = 'public.apple_tokens'::regclass), 'apple_tokens has RLS on');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000001","role":"authenticated"}';
select throws_ok($$select * from public.apple_tokens$$, '42501', null, 'signed-in users cannot read tokens');
select throws_ok($$insert into public.apple_tokens (auth_user_id, refresh_token) values ('00000000-0000-4000-8000-000000000001', 'x')$$,
  '42501', null, 'signed-in users cannot write tokens');
reset role;
set local role anon;
select throws_ok($$select * from public.apple_tokens$$, '42501', null, 'anon cannot read tokens');
reset role;
set local role service_role;
select lives_ok($$insert into public.apple_tokens (auth_user_id, refresh_token) values ('00000000-0000-4000-8000-000000000009', 'r-token')$$,
  'service role can store a token');
select is((select count(*) from public.apple_tokens), 1::bigint, 'service role can read it back');
reset role;
select lives_ok($$delete from auth.users where id = '00000000-0000-4000-8000-000000000009'$$, 'auth user without a profile can be deleted');
select is((select count(*) from public.apple_tokens), 0::bigint, 'token is removed with its auth user');

-- ===========================================================================
-- E. one active couple per person
-- ===========================================================================
insert into public.couples (id, inviter_id, invited_id, status)
values ('00000000-0000-4000-8000-0000000000e1', '00000000-0000-4000-8000-000000000004', '00000000-0000-4000-8000-000000000005', 'pending'),
       ('00000000-0000-4000-8000-0000000000e2', '00000000-0000-4000-8000-000000000006', '00000000-0000-4000-8000-000000000007', 'pending');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000004","role":"authenticated"}';
select lives_ok($$select public.add_offline_partner('Pat')$$, 'inviter pairs with a phone-only partner after sending a request');

reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000005","role":"authenticated"}';
select throws_ok($$select public.respond_pair_request('00000000-0000-4000-8000-0000000000e1', true)$$, 'P0001', 'already paired',
  'accepting a request from someone who has since paired is refused');

reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000007","role":"authenticated"}';
select lives_ok($$select public.respond_pair_request('00000000-0000-4000-8000-0000000000e2', true)$$, 'an ordinary accept still works');
reset role;
select is((select status::text from public.couples where id = '00000000-0000-4000-8000-0000000000e2'), 'accepted', 'and the couple is accepted');
select throws_ok($$insert into public.couples (inviter_id, invited_id, status)
                   values ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000003', 'accepted')$$,
  'P0001', 'already paired', 'a second accepted couple for the same person is impossible');

-- ===========================================================================
-- F. leftover privileges and defaults
-- ===========================================================================
select ok(not has_table_privilege('anon', 'public.admins', 'truncate'),                        'anon cannot truncate admins');
select ok(not has_table_privilege('authenticated', 'public.ideas', 'truncate'),                'authenticated cannot truncate ideas');
select ok(not has_table_privilege('authenticated', 'public.ideas', 'trigger'),                 'authenticated cannot add triggers');
select ok(not has_table_privilege('authenticated', 'public.storage_purge_queue', 'references'), 'authenticated has no references privilege');
select ok(has_table_privilege('authenticated', 'public.ideas', 'select'),                      'authenticated can still select ideas');
select ok(has_column_privilege('authenticated', 'public.ideas', 'title', 'update'),            'title stays editable');
select ok(not has_column_privilege('authenticated', 'public.ideas', 'status', 'update'),       'status stays RPC-only');
select ok(not has_function_privilege('anon', 'public.search_profiles(text)', 'execute'),       'anon cannot execute new RPCs');
select ok(has_function_privilege('authenticated', 'public.search_profiles(text)', 'execute'),  'authenticated can execute new RPCs');

-- guards: any future migration that leaves something reachable fails here
select is((select count(*) from information_schema.role_table_grants where grantee = 'anon' and table_schema = 'public'), 0::bigint,
  'anon has no privilege on any public table');
select is((select count(*) from information_schema.role_table_grants
           where grantee = 'authenticated' and table_schema = 'public'
             and privilege_type in ('TRUNCATE', 'REFERENCES', 'TRIGGER')), 0::bigint,
  'authenticated has no truncate/references/trigger on any public table');
select is((select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')), 0::bigint,
  'anon can execute no public function');

-- ===========================================================================
-- G. suspension is reversible; moderator removals are not
-- ===========================================================================
insert into public.ideas (id, creator_id, couple_id, title, status, completed_at, shared_at, shared_by, hidden_at, hidden_reason) values
  ('00000000-0000-4000-8000-0000000000a3', '00000000-0000-4000-8000-000000000002', '00000000-0000-4000-8000-0000000000c1', 'Shared A', 'completed', now(), now(), '00000000-0000-4000-8000-000000000002', null, null),
  ('00000000-0000-4000-8000-0000000000a4', '00000000-0000-4000-8000-000000000002', '00000000-0000-4000-8000-0000000000c1', 'Shared B', 'completed', now(), now(), '00000000-0000-4000-8000-000000000002', now(), 'removed by moderator');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000008","role":"authenticated"}';
select lives_ok($$select public.admin_set_suspended('00000000-0000-4000-8000-000000000002', true, 'test')$$, 'admin suspends');
reset role;
select is((select hidden_reason from public.ideas where id = '00000000-0000-4000-8000-0000000000a3'), 'owner suspended', 'suspension hides what they shared');
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000008","role":"authenticated"}';
select lives_ok($$select public.admin_set_suspended('00000000-0000-4000-8000-000000000002', false, 'test')$$, 'admin unsuspends');
reset role;
select is((select hidden_at from public.ideas where id = '00000000-0000-4000-8000-0000000000a3'), null, 'unsuspending restores it');
select isnt((select hidden_at from public.ideas where id = '00000000-0000-4000-8000-0000000000a4'), null, 'a moderator removal stays removed');

-- ===========================================================================
-- H. discover_ideas caps its page size
-- ===========================================================================
insert into public.ideas (creator_id, title, status, completed_at, shared_at, shared_by)
select '00000000-0000-4000-8000-000000000003', 'd' || n, 'completed', now(), now(), '00000000-0000-4000-8000-000000000003'
from generate_series(1, 105) n;

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000001","role":"authenticated"}';
select is((select count(*) from public.discover_ideas(null, null, 100000, 0)), 100::bigint, 'page size is capped at 100');
select is((select count(*) from public.discover_ideas(null, null, -5, 0)), 0::bigint, 'a negative limit returns nothing');

-- ===========================================================================
-- I. at most 6 photos per review
-- ===========================================================================
reset role;
insert into public.ideas (id, creator_id, couple_id, title, status, completed_at, completed_by) values
  ('00000000-0000-4000-8000-0000000000a5', '00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-0000000000c1', 'Photo date', 'completed', now(), '00000000-0000-4000-8000-000000000001');
insert into public.reviews (id, idea_id, author_id, entered_by_id, rating) values
  ('00000000-0000-4000-8000-0000000000b1', '00000000-0000-4000-8000-0000000000a5', '00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000001', 5),
  ('00000000-0000-4000-8000-0000000000b2', '00000000-0000-4000-8000-0000000000a5', '00000000-0000-4000-8000-000000000002', '00000000-0000-4000-8000-000000000002', 4);
insert into public.review_photos (id, review_id, storage_path, position) values
  ('00000000-0000-4000-8000-0000000000f1', '00000000-0000-4000-8000-0000000000b1', 'riley/1', 0);
insert into public.review_photos (review_id, storage_path, position)
select '00000000-0000-4000-8000-0000000000b1', 'riley/' || n, n from generate_series(2, 6) n;
insert into public.review_photos (id, review_id, storage_path, shareable) values
  ('00000000-0000-4000-8000-0000000000f2', '00000000-0000-4000-8000-0000000000b2', 'sam/1', false),
  ('00000000-0000-4000-8000-0000000000f3', '00000000-0000-4000-8000-0000000000b2', 'sam/2', true);

select is((select count(*) from public.review_photos where review_id = '00000000-0000-4000-8000-0000000000b1'), 6::bigint, 'six photos are allowed');
select throws_ok($$insert into public.review_photos (review_id, storage_path) values ('00000000-0000-4000-8000-0000000000b1', 'riley/7')$$,
  'P0001', 'at most 6 photos per review', 'a seventh photo is refused');

-- ===========================================================================
-- J. a partner's photo is published only if its author marked it shareable
-- ===========================================================================
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000001","role":"authenticated"}';
select throws_ok($$select public.publish_idea('00000000-0000-4000-8000-0000000000a5',
  array['00000000-0000-4000-8000-0000000000f1', '00000000-0000-4000-8000-0000000000f2']::uuid[])$$,
  'P0001', 'photo is not marked shareable by its author', 'cannot publish a partner photo they did not allow');
select lives_ok($$select public.publish_idea('00000000-0000-4000-8000-0000000000a5',
  array['00000000-0000-4000-8000-0000000000f1', '00000000-0000-4000-8000-0000000000f3']::uuid[])$$,
  'own photo plus an allowed partner photo publishes');
select is((select count(*) from public.idea_shared_photos where idea_id = '00000000-0000-4000-8000-0000000000a5'), 2::bigint, 'both photos are attached');
select is(tests.affected($$update public.review_photos set shareable = true where id = '00000000-0000-4000-8000-0000000000f2'$$), 0,
  'you cannot mark your partner''s photo shareable');

reset role;
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}';
select is(tests.affected($$update public.review_photos set shareable = true where id = '00000000-0000-4000-8000-0000000000f2'$$), 1,
  'the author can mark their own photo shareable');
select is(tests.affected($$update public.review_photos set shareable = false where id = '00000000-0000-4000-8000-0000000000f3'$$), 1,
  'the author can withdraw a photo');
select is((select count(*) from public.idea_shared_photos where idea_id = '00000000-0000-4000-8000-0000000000a5'), 1::bigint,
  'withdrawing removes it from the published idea');

reset role;
select ok(has_column_privilege('authenticated', 'public.review_photos', 'shareable', 'update'), 'shareable is a granted column');

select * from finish();
rollback;

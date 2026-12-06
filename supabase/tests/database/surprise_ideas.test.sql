-- Surprise ideas: hidden only from the start. Once an idea has been shared, nobody can hide it.
begin;
create extension if not exists pgtap with schema extensions;
select plan(7);

create schema tests;
grant usage on schema tests to anon, authenticated, service_role;

create function tests.mk_user(p_id uuid, p_handle text, p_name text, p_color text)
returns void language sql as $$
  insert into auth.users (id, instance_id, aud, role, email)
  values (p_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', p_id::text || '@x.test');
  insert into public.profiles (id, auth_user_id, name, handle, color, onboarding_step)
  values (p_id, p_id, p_name, p_handle, p_color, 'done');
$$;

create function tests.affected(p_sql text) returns int language plpgsql as $$
declare n int;
begin execute p_sql; get diagnostics n = row_count; return n; end $$;
grant execute on function tests.affected(text) to anon, authenticated, service_role;

-- riley 01 + sam 02, paired
select tests.mk_user('00000000-0000-4000-8000-000000000001', 'riley', 'Riley', 'rose');
select tests.mk_user('00000000-0000-4000-8000-000000000002', 'sam',   'Sam',   'teal');
insert into public.couples (id, inviter_id, invited_id, status, responded_at)
values ('00000000-0000-4000-8000-0000000000c1', '00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-000000000002', 'accepted', now());
insert into public.ideas (id, creator_id, couple_id, title, visibility) values
  ('00000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-0000000000c1', 'Open plan', 'shared'),
  ('00000000-0000-4000-8000-0000000000a2', '00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-0000000000c1', 'Surprise',  'private');

set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}';
select throws_ok($$update public.ideas set visibility = 'private' where id = '00000000-0000-4000-8000-0000000000a1'$$,
  '23514', null, 'a partner cannot hide an idea from the person who created it');

set local request.jwt.claims = '{"sub":"00000000-0000-4000-8000-000000000001","role":"authenticated"}';
select throws_ok($$update public.ideas set visibility = 'private' where id = '00000000-0000-4000-8000-0000000000a1'$$,
  '23514', null, 'the creator cannot hide an idea their partner may have seen');
select is((select visibility::text from public.ideas where id = '00000000-0000-4000-8000-0000000000a1'), 'shared',
  'the idea stays shared');
select is(tests.affected($$update public.ideas set title = 'Surprise!' where id = '00000000-0000-4000-8000-0000000000a2'$$), 1,
  'a surprise can still be edited');
select is(tests.affected($$update public.ideas set visibility = 'shared' where id = '00000000-0000-4000-8000-0000000000a2'$$), 1,
  'the creator can reveal it');
select throws_ok($$update public.ideas set visibility = 'private' where id = '00000000-0000-4000-8000-0000000000a2'$$,
  '23514', null, 'a revealed surprise cannot be hidden again');
select lives_ok($$insert into public.ideas (creator_id, couple_id, title, visibility) values
  ('00000000-0000-4000-8000-000000000001', '00000000-0000-4000-8000-0000000000c1', 'New surprise', 'private')$$,
  'a new idea can start as a surprise');

select * from finish();
rollback;

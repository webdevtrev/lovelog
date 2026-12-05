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
select tests.mk_user(1,  'riley', 'rose');  select tests.mk_user(2,  'sam',   'teal');
select tests.mk_user(3,  'xena',  'teal');  select tests.mk_user(4,  'ann',   'rose');
select tests.mk_user(5,  'bob',   'rose');  select tests.mk_user(6,  'cam',   'teal');
select tests.mk_user(7,  'dan',   'teal');  select tests.mk_user(9,  'fox',   'teal');
select tests.mk_user(10, 'p10',   'rose');  select tests.mk_user(11, 'p11',   'rose');
select tests.mk_user(12, 'p12',   'rose');  select tests.mk_user(13, 'p13',   'rose');
select tests.mk_user(14, 'p14',   'rose');  select tests.mk_user(15, 'p15',   'teal');
select tests.mk_user(16, 'p16',   'rose');  select tests.mk_user(17, 'p17',   'teal');
select tests.mk_user(18, 'p18',   'rose');  select tests.mk_user(19, 'p19',   'teal');
select tests.mk_couple(20, 1, 2);                      -- riley + sam
select tests.mk_couple(40, 16, 17, 'ended');           -- archived, will be re-paired
select tests.mk_couple(41, 18, 19, 'ended');           -- archived, stays archived
insert into public.profiles (id, managed_by, name, color, onboarding_step)
values (tests.u(30), tests.u(4), 'Someone', 'teal', 'done');     -- a phone-only profile that is not bob's
insert into public.blocks (blocker_id, blocked_id) values (tests.u(9), tests.u(5));   -- fox blocked bob

-- add_offline_partner -------------------------------------------------------
select tests.as_user(tests.u(4));
select lives_ok($$select public.add_offline_partner('Morgan')$$, 'add a partner who is on this phone');
select tests.as_owner();
select is((select count(*) from public.couples c join public.profiles p on p.id = c.invited_id
           where c.inviter_id = tests.u(4) and c.status = 'accepted' and p.managed_by = tests.u(4)), 1::bigint,
  'it creates an accepted couple with a managed profile');
select is((select color from public.profiles where managed_by = tests.u(4) and id <> tests.u(30)), 'teal', 'the phone-only partner gets the other color');
select is((select handle from public.profiles where managed_by = tests.u(4) and id <> tests.u(30)), null, 'and has no handle');
select tests.as_user(tests.u(4));
select throws_ok($$select public.add_offline_partner('Again')$$, 'P0001', 'already paired', 'cannot add a second partner');
select tests.as_user(tests.u(1));
select throws_ok($$select public.add_offline_partner('Pat')$$, 'P0001', 'already paired', 'a paired person cannot add one either');
select tests.as_user(tests.u(4));
select lives_ok($$select public.end_couple()$$, 'unpair (remove the phone-only partner)');
select tests.as_owner();
select is((select count(*) from public.couples where inviter_id = tests.u(4) and status = 'ended' and ended_at is not null), 1::bigint,
  'the couple is archived, not deleted');
select tests.as_user(tests.u(4));
select throws_ok($$select public.end_couple()$$, 'P0001', 'not paired', 'unpairing twice is refused');

-- send_pair_request ---------------------------------------------------------
select tests.as_user(tests.u(5));
select throws_ok($$select public.send_pair_request(tests.u(5))$$, 'P0001', 'cannot pair with yourself', 'not with yourself');
select throws_ok($$select public.send_pair_request(tests.u(999))$$, 'P0001', 'recipient not found', 'unknown person');
select throws_ok($$select public.send_pair_request(tests.u(30))$$, 'P0001', 'recipient not found', 'a phone-only profile cannot receive requests');
select throws_ok($$select public.send_pair_request(tests.u(9))$$, 'P0001', 'recipient not found', 'someone who blocked you looks like no one');
select throws_ok($$select public.send_pair_request(tests.u(1))$$, 'P0001', 'recipient already paired', 'recipient is already paired');
select throws_ok($$select public.send_pair_request(tests.u(7), tests.u(30))$$, 'P0001', 'not your offline partner', 'cannot claim someone else''s phone-only partner');
select tests.as_user(tests.u(1));
select throws_ok($$select public.send_pair_request(tests.u(5))$$, 'P0001', 'already paired', 'a paired sender is refused');
select tests.as_user(tests.u(5));
select lives_ok($$select public.send_pair_request(tests.u(6))$$, 'send a request');
select ok(tests.fails($$select public.send_pair_request(tests.u(6))$$), 'a second open request to the same person is refused');

-- cancel / decline / respond errors ----------------------------------------
select tests.as_user(tests.u(6));
select throws_ok($$select public.cancel_pair_request((select id from public.couples where inviter_id = tests.u(5) and invited_id = tests.u(6)))$$,
  'P0001', 'no such pending request', 'only the sender can cancel');
select throws_ok($$select public.respond_pair_request(tests.u(999), true)$$, 'P0001', 'no such pending request', 'responding to nothing');
select tests.as_user(tests.u(5));
select throws_ok($$select public.respond_pair_request((select id from public.couples where inviter_id = tests.u(5) and invited_id = tests.u(6)), true)$$,
  'P0001', 'no such pending request', 'the sender cannot accept their own request');
select lives_ok($$select public.cancel_pair_request((select id from public.couples where inviter_id = tests.u(5) and invited_id = tests.u(6)))$$, 'sender cancels');
select tests.as_owner();
select is((select status::text from public.couples where inviter_id = tests.u(5) and invited_id = tests.u(6)), 'cancelled', 'request is cancelled');
select tests.as_user(tests.u(5));
select lives_ok($$select public.send_pair_request(tests.u(6))$$, 'can ask again after cancelling');
select tests.as_user(tests.u(6));
select lives_ok($$select public.respond_pair_request((select id from public.couples where inviter_id = tests.u(5) and invited_id = tests.u(6) and status = 'pending'), false)$$, 'recipient declines');
select tests.as_user(tests.u(5));
select lives_ok($$select public.send_pair_request(tests.u(6))$$, 'can ask again after a decline');

-- ordinary accept, no color clash -------------------------------------------
select tests.as_user(tests.u(6));
select lives_ok($$select public.respond_pair_request((select id from public.couples where inviter_id = tests.u(5) and invited_id = tests.u(6) and status = 'pending'), true)$$, 'accept');
select tests.as_owner();
select is((select count(*) from public.couples where inviter_id = tests.u(5) and invited_id = tests.u(6) and status = 'accepted'), 1::bigint, 'they are paired');
select is((select color from public.profiles where id = tests.u(5)) || (select color from public.profiles where id = tests.u(6)), 'roseteal', 'colors untouched when they already differ');

-- color clash ---------------------------------------------------------------
select tests.as_user(tests.u(10));
select public.send_pair_request(tests.u(11));
select tests.as_user(tests.u(11));
select public.respond_pair_request((select id from public.couples where inviter_id = tests.u(10) and status = 'pending'), true);
select tests.as_owner();
select is((select color from public.profiles where id = tests.u(10)) || (select color from public.profiles where id = tests.u(11)), 'roseteal',
  'same color: the accepter switches by default');
select tests.as_user(tests.u(12));
select public.send_pair_request(tests.u(13));
select tests.as_user(tests.u(13));
select public.respond_pair_request((select id from public.couples where inviter_id = tests.u(12) and status = 'pending'), true, true);
select tests.as_owner();
select is((select color from public.profiles where id = tests.u(12)) || (select color from public.profiles where id = tests.u(13)), 'tealrose',
  'same color: the accepter can keep theirs, the sender switches');

-- claim: phone-only partner becomes a real person ----------------------------
select tests.as_user(tests.u(14));
select public.add_offline_partner('Morgan');
select tests.as_owner();
create temp table claim_before as
  select c.id as couple_id, c.invited_id as ph from public.couples c where c.inviter_id = tests.u(14) and c.status = 'accepted';
insert into public.ideas (id, creator_id, couple_id, title, status, completed_at)
select tests.u(50), ph, couple_id, 'Made by Morgan', 'completed', now() from claim_before;
insert into public.ideas (id, creator_id, couple_id, title, status, completed_at)
select tests.u(51), tests.u(14), couple_id, 'Made by Riley', 'completed', now() from claim_before;
insert into public.reviews (idea_id, author_id, entered_by_id, rating)
select tests.u(51), ph, tests.u(14), 4 from claim_before;
select tests.as_user(tests.u(14));
select lives_ok($$select public.send_pair_request(tests.u(15), (select id from public.profiles where managed_by = tests.u(14)))$$, 'send a claiming request');
select tests.as_user(tests.u(15));
select lives_ok($$select public.respond_pair_request((select id from public.couples where claims_placeholder_id is not null and invited_id = tests.u(15)), true)$$, 'the real person accepts');
select tests.as_owner();
select is((select count(*) from public.couples where status = 'accepted' and tests.u(14) in (inviter_id, invited_id)), 1::bigint, 'still exactly one couple');
select is((select c.id from public.couples c where c.status = 'accepted' and tests.u(14) in (c.inviter_id, c.invited_id)),
          (select couple_id from claim_before), 'it is the same couple, so history is kept');
select is((select count(*) from public.profiles where managed_by = tests.u(14)), 0::bigint, 'the placeholder is gone');
select is((select count(*) from public.couples where claims_placeholder_id is not null), 0::bigint, 'the claim request row is gone');
select is((select creator_id from public.ideas where id = tests.u(50)), tests.u(15), 'ideas the placeholder made now belong to the real person');
select is((select author_id from public.reviews where idea_id = tests.u(51)), tests.u(15), 'their review now belongs to them');
select is((select entered_by_id from public.reviews where idea_id = tests.u(51)), tests.u(14), 'and still says it was written on the other phone');
select is((select color from public.profiles where id = tests.u(15)), 'teal', 'the real person keeps their color');

-- claim offer: someone asks to pair with a person whose partner is on their phone (#22)
select tests.as_owner();
select tests.mk_user(60, 'm60', 'rose');  select tests.mk_user(61, 'n61', 'teal');
select tests.mk_user(62, 'n62', 'rose');  select tests.mk_user(63, 'n63', 'teal');
select tests.mk_user(64, 'm64', 'rose');  select tests.mk_user(65, 'n65', 'rose');
select tests.mk_user(66, 'm66', 'rose');  select tests.mk_user(67, 'n67', 'teal');
select tests.mk_user(68, 'm68', 'rose');  select tests.mk_user(69, 'n69', 'teal');

-- a request sent before the phone partner existed is not an offer
select tests.as_user(tests.u(67));
select public.send_pair_request(tests.u(66));
select tests.as_user(tests.u(66));
select public.add_offline_partner('Later');
select throws_ok($$select public.respond_pair_request((select id from public.couples where inviter_id = tests.u(67)), true)$$,
  'P0001', 'already paired', 'a request sent before the phone partner existed is refused as before');
select throws_ok($$select public.respond_pair_request((select id from public.couples where inviter_id = tests.u(67)), true, false, true)$$,
  'P0001', 'not your offline partner', 'and can never merge them, even when confirmed');

select tests.as_user(tests.u(60));
select public.add_offline_partner('Morgan');
select tests.as_owner();
create temp table offer_before as
  select c.id as couple_id, c.invited_id as ph from public.couples c where c.inviter_id = tests.u(60) and c.status = 'accepted';
grant select on offer_before to authenticated;
insert into public.ideas (id, creator_id, couple_id, title, status, completed_at)
select tests.u(70), ph, couple_id, 'Made by the phone partner', 'completed', now() from offer_before;
insert into public.reviews (idea_id, author_id, entered_by_id, rating)
select tests.u(70), ph, tests.u(60), 4 from offer_before;

select tests.as_user(tests.u(61));
select lives_ok($$select public.send_pair_request(tests.u(60))$$, 'a request to someone with a phone partner goes through as an offer');
select is((select claims_placeholder_id from public.couples where inviter_id = tests.u(61)), (select ph from offer_before), 'it is marked as a claim on that profile');
select is((select count(*) from public.profiles where id = (select ph from offer_before)), 0::bigint, 'the sender still cannot see the phone partner');
select throws_ok($$select public.send_pair_request(tests.u(60))$$, 'P0001', 'request already sent', 'asking twice says so');
select tests.as_user(tests.u(62));
select lives_ok($$select public.send_pair_request(tests.u(60))$$, 'a second person can offer too');

select tests.as_user(tests.u(60));
select throws_ok($$select public.respond_pair_request((select id from public.couples where inviter_id = tests.u(61)), true)$$,
  'P0001', 'already paired', 'accepting an offer without confirming it changes nothing (older app builds)');
select lives_ok($$select public.respond_pair_request((select id from public.couples where inviter_id = tests.u(62)), false)$$, 'an offer can be declined');
select tests.as_owner();
select is((select count(*) from public.profiles where id = (select ph from offer_before)), 1::bigint, 'declining keeps the phone partner');
select tests.as_user(tests.u(62));
select lives_ok($$select public.send_pair_request(tests.u(60))$$, 'and they can ask again');

-- the manager had also sent their own claim request elsewhere
select tests.as_user(tests.u(60));
select public.send_pair_request(tests.u(63), (select ph from offer_before));
select tests.as_user(tests.u(63));
select throws_ok($$select public.send_pair_request(tests.u(60))$$, 'P0001', 'they already asked you', 'a request is already waiting the other way');

select tests.as_user(tests.u(60));
select is(public.respond_pair_request((select id from public.couples where inviter_id = tests.u(61)), true, false, true),
  (select couple_id from offer_before), 'confirming the offer keeps the same couple');
select tests.as_owner();
select is((select invited_id from public.couples where id = (select couple_id from offer_before)), tests.u(61), 'the sender takes the phone partner''s place');
select is((select count(*) from public.profiles where id = (select ph from offer_before)), 0::bigint, 'the phone profile is gone');
select is((select creator_id from public.ideas where id = tests.u(70)), tests.u(61), 'ideas move to the sender');
select is((select author_id from public.reviews where idea_id = tests.u(70)), tests.u(61), 'reviews move to the sender');
select is((select entered_by_id from public.reviews where idea_id = tests.u(70)), tests.u(60), 'and still say whose phone');
select is((select count(*) from public.couples where inviter_id = tests.u(61) or invited_id = tests.u(61)), 1::bigint, 'the offer row is gone');
select is((select status::text from public.couples where inviter_id = tests.u(62) and status <> 'declined'), null, 'no other offer stays open');
select is((select status::text from public.couples where inviter_id = tests.u(60) and invited_id = tests.u(63)), 'cancelled', 'the manager''s own claim request is cancelled');

-- same color: the usual clash rule between the two real people
select tests.as_user(tests.u(64));
select public.add_offline_partner('Sky');
select tests.as_user(tests.u(65));
select public.send_pair_request(tests.u(64));
select tests.as_user(tests.u(64));
select lives_ok($$select public.respond_pair_request((select id from public.couples where inviter_id = tests.u(65)), true, true, true)$$, 'confirm, keeping my color');
select tests.as_owner();
select is((select color from public.profiles where id = tests.u(64)) || (select color from public.profiles where id = tests.u(65)), 'roseteal', 'the sender switches');

-- the sender paired with someone else in the meantime
select tests.as_user(tests.u(68));
select public.add_offline_partner('Quin');
select tests.as_user(tests.u(69));
select public.send_pair_request(tests.u(68));
select public.add_offline_partner('Busy');
select tests.as_user(tests.u(68));
select throws_ok($$select public.respond_pair_request((select id from public.couples where inviter_id = tests.u(69) and status = 'pending'), true, false, true)$$,
  'P0001', 'sender already paired', 'a sender who has since paired is refused');
-- the phone partner was removed in the meantime
select tests.as_user(tests.u(69));
select public.end_couple();
select tests.as_user(tests.u(68));
select public.end_couple();
select throws_ok($$select public.respond_pair_request((select id from public.couples where inviter_id = tests.u(69) and status = 'pending'), true, false, true)$$,
  'P0001', 'not your offline partner', 'a removed phone partner is not merged out of the archive');
select lives_ok($$select public.respond_pair_request((select id from public.couples where inviter_id = tests.u(69) and status = 'pending'), true)$$,
  'it can then be accepted as an ordinary request');
select tests.as_owner();
select is((select count(*) from public.profiles where managed_by = tests.u(68)), 1::bigint, 'and the archived phone partner is untouched');
select is((select claims_placeholder_id from public.couples where inviter_id = tests.u(69) and invited_id = tests.u(68)), null, 'the accepted couple carries no claim');

-- a claim request can be cancelled and declined (it used to break couple_claim_only_pending)
select tests.as_owner();
select tests.mk_user(80, 'm80', 'rose');  select tests.mk_user(81, 'n81', 'teal');
select tests.as_user(tests.u(80));
select public.add_offline_partner('Ash');
select public.send_pair_request(tests.u(81), (select id from public.profiles where managed_by = tests.u(80)));
select lives_ok($$select public.cancel_pair_request((select id from public.couples where inviter_id = tests.u(80) and status = 'pending'))$$, 'a claim request can be cancelled');
select public.send_pair_request(tests.u(81), (select id from public.profiles where managed_by = tests.u(80)));
select tests.as_user(tests.u(81));
select lives_ok($$select public.respond_pair_request((select id from public.couples where inviter_id = tests.u(80) and status = 'pending'), false)$$, 'and declined');

-- re-pairing reopens the archive -------------------------------------------
select tests.as_user(tests.u(17));
select public.send_pair_request(tests.u(16));
select tests.as_user(tests.u(16));
select lives_ok($$select public.respond_pair_request((select id from public.couples where inviter_id = tests.u(17) and status = 'pending'), true)$$, 'accept a request from an ex');
select tests.as_owner();
select is((select count(*) from public.couples where tests.u(16) in (inviter_id, invited_id)), 1::bigint, 'no new couple was created');
select is((select status::text from public.couples where id = tests.u(40)), 'accepted', 'the archived couple is reopened');
select is((select ended_at from public.couples where id = tests.u(40)), null, 'and is no longer ended');

-- colors --------------------------------------------------------------------
select tests.as_user(tests.u(1));
select lives_ok($$select public.swap_colors()$$, 'swap colors with your partner');
select tests.as_owner();
select is((select color from public.profiles where id = tests.u(1)) || (select color from public.profiles where id = tests.u(2)), 'tealrose', 'colors swapped');
select tests.as_user(tests.u(3));
select throws_ok($$select public.swap_colors()$$, 'P0001', 'not paired', 'cannot swap when unpaired');
select lives_ok($$select public.set_my_color('rose')$$, 'an unpaired person picks any color');
select throws_ok($$select public.set_my_color('purple')$$, 'P0001', 'unknown color', 'unknown colors are refused');
select tests.as_user(tests.u(1));
select lives_ok($$select public.set_my_color('rose')$$, 'take your partner''s color');
select tests.as_owner();
select is((select color from public.profiles where id = tests.u(1)) || (select color from public.profiles where id = tests.u(2)), 'roseteal', 'the partner is moved to yours, so no one shares a color');
select ok(not has_column_privilege('authenticated', 'public.profiles', 'color', 'update'), 'color is only changed through RPCs');
select ok(not has_column_privilege('authenticated', 'public.couples', 'status', 'update'), 'couple status is only changed through RPCs');

-- relationship dates + stage ------------------------------------------------
select tests.as_user(tests.u(1));
select is((select public.relationship_stage(c) from public.couples c where c.id = tests.u(20)), null, 'no dates, no stage');
select is(tests.affected($$update public.couples set dating_since = '2024-01-01' where id = tests.u(20)$$), 1, 'a partner sets the dating date');
select is((select public.relationship_stage(c) from public.couples c where c.id = tests.u(20)), 'dating', 'dating');
select tests.affected($$update public.couples set engaged_on = '2025-01-01' where id = tests.u(20)$$);
select is((select public.relationship_stage(c) from public.couples c where c.id = tests.u(20)), 'engaged', 'engaged beats dating');
select tests.affected($$update public.couples set married_on = '2026-01-01' where id = tests.u(20)$$);
select is((select public.relationship_stage(c) from public.couples c where c.id = tests.u(20)), 'married', 'married beats engaged');
select tests.as_user(tests.u(18));
select is(tests.affected($$update public.couples set dating_since = '2020-01-01' where id = tests.u(41)$$), 0, 'an archived couple''s dates are read-only');
select tests.as_user(tests.u(3));
select is((select count(*) from public.couples where id = tests.u(20)), 0::bigint, 'a stranger cannot see your couple');
select is(tests.affected($$update public.couples set dating_since = '1999-01-01' where id = tests.u(20)$$), 0, 'or edit it');

select * from finish();
rollback;

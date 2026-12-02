-- =============================================================================
-- Love Log — local/CI seed data (never run against prod)
-- =============================================================================
-- Everyone signs in with  <handle>@lovelog.test  /  password123
--
--   jordan (rose) + sam (teal)   paired couple with history (plans, lived dates, reviews, a published date)
--   riley  (rose)                solo user
--   dana   (rose) + Morgan       dana's phone-only partner (Morgan has no account)
--   casey  (teal)                stranger who has published a date to the community
--   admin  (rose)                moderator (listed in public.admins)
--
-- pgTAP tests assume an empty database, so run them with:  supabase db reset --no-seed
-- =============================================================================

insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                        raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
                        confirmation_token, recovery_token, email_change_token_new, email_change)
with seed_people(n, handle, name, color) as (values
  (1, 'jordan', 'Jordan', 'rose'), (2, 'sam',   'Sam',   'teal'), (3, 'riley', 'Riley', 'rose'),
  (4, 'dana',   'Dana',   'rose'), (6, 'casey', 'Casey', 'teal'), (7, 'admin', 'Admin', 'rose'))
select '00000000-0000-0000-0000-000000000000', ('a0000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid,
       'authenticated', 'authenticated', handle || '@lovelog.test',
       extensions.crypt('password123', extensions.gen_salt('bf')), now(),
       '{"provider":"email","providers":["email"]}'::jsonb, jsonb_build_object('name', name), now(), now(), '', '', '', ''
from seed_people;

insert into auth.identities (id, user_id, identity_data, provider, provider_id, last_sign_in_at, created_at, updated_at)
with seed_people(n, handle, name, color) as (values
  (1, 'jordan', 'Jordan', 'rose'), (2, 'sam',   'Sam',   'teal'), (3, 'riley', 'Riley', 'rose'),
  (4, 'dana',   'Dana',   'rose'), (6, 'casey', 'Casey', 'teal'), (7, 'admin', 'Admin', 'rose'))
select gen_random_uuid(), ('a0000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid,
       jsonb_build_object('sub', ('a0000000-0000-4000-8000-' || lpad(n::text, 12, '0')), 'email', handle || '@lovelog.test'),
       'email', ('a0000000-0000-4000-8000-' || lpad(n::text, 12, '0')), now(), now(), now()
from seed_people;

insert into public.profiles (id, auth_user_id, name, handle, color, onboarding_step)
with seed_people(n, handle, name, color) as (values
  (1, 'jordan', 'Jordan', 'rose'), (2, 'sam',   'Sam',   'teal'), (3, 'riley', 'Riley', 'rose'),
  (4, 'dana',   'Dana',   'rose'), (6, 'casey', 'Casey', 'teal'), (7, 'admin', 'Admin', 'rose'))
select ('a0000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid, ('a0000000-0000-4000-8000-' || lpad(n::text, 12, '0'))::uuid,
       name, handle, color, 'done'
from seed_people;

-- Morgan: Dana's partner on this phone
insert into public.profiles (id, managed_by, name, color, onboarding_step)
values ('a0000000-0000-4000-8000-000000000005', 'a0000000-0000-4000-8000-000000000004', 'Morgan', 'teal', 'done');

insert into public.admins (profile_id) values ('a0000000-0000-4000-8000-000000000007');

-- couples ---------------------------------------------------------------------
insert into public.couples (id, inviter_id, invited_id, status, responded_at, dating_since, engaged_on) values
  ('c0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000002', 'accepted', now() - interval '400 days', '2023-02-14', '2025-06-01'),
  ('c0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000004', 'a0000000-0000-4000-8000-000000000005', 'accepted', now() - interval '60 days', '2024-09-01', null);

-- ideas -----------------------------------------------------------------------
-- Jordan + Sam
insert into public.ideas (id, creator_id, couple_id, title, description, category, place_name, address, location, status, scheduled_at, completed_at, completed_by, visibility, shared_at, shared_by) values
 ('10000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000001', 'c0000000-0000-4000-8000-000000000001',
  'Dinner at the pasta place', 'The one with the candles.', 'dinner', 'Trattoria Luna', '12 Alder St, Portland, OR',
  extensions.st_setsrid(extensions.st_makepoint(-122.6765, 45.5231), 4326)::extensions.geography,
  'idea', now() + interval '7 days', null, null, 'shared', null, null),
 ('10000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000002', 'c0000000-0000-4000-8000-000000000001',
  'Kayak on the river', null, 'outdoors', null, null, null,
  'idea', null, null, null, 'shared', null, null),
 ('10000000-0000-4000-8000-000000000003', 'a0000000-0000-4000-8000-000000000001', 'c0000000-0000-4000-8000-000000000001',
  'Sunset hike at Powell Butte', 'Bring the good snacks.', 'outdoors', 'Powell Butte Nature Park', '16160 SE Powell Blvd, Portland, OR',
  extensions.st_setsrid(extensions.st_makepoint(-122.4947, 45.4891), 4326)::extensions.geography,
  'completed', now() - interval '30 days', now() - interval '30 days', 'a0000000-0000-4000-8000-000000000001', 'shared', now() - interval '20 days', 'a0000000-0000-4000-8000-000000000001'),
 ('10000000-0000-4000-8000-000000000004', 'a0000000-0000-4000-8000-000000000002', 'c0000000-0000-4000-8000-000000000001',
  'Pottery class', 'Wheel throwing, beginners.', 'culture', 'Clay Collective', '801 NE Alberta St, Portland, OR',
  extensions.st_setsrid(extensions.st_makepoint(-122.6558, 45.5589), 4326)::extensions.geography,
  'completed', now() - interval '10 days', now() - interval '10 days', 'a0000000-0000-4000-8000-000000000002', 'shared', null, null),
 ('10000000-0000-4000-8000-000000000005', 'a0000000-0000-4000-8000-000000000001', 'c0000000-0000-4000-8000-000000000001',
  'Surprise weekend away', 'Sam does not know yet.', 'playful', null, null, null,
  'idea', now() + interval '45 days', null, null, 'private', null, null);

-- Riley (solo)
insert into public.ideas (id, creator_id, couple_id, title, category, place_name, status, scheduled_at, completed_at, completed_by) values
 ('10000000-0000-4000-8000-000000000011', 'a0000000-0000-4000-8000-000000000003', null, 'Farmers market and coffee', 'dinner', 'Saturday Market', 'idea', null, null, null),
 ('10000000-0000-4000-8000-000000000012', 'a0000000-0000-4000-8000-000000000003', null, 'Solo museum afternoon', 'culture', 'Art Museum', 'completed', now() - interval '14 days', now() - interval '14 days', 'a0000000-0000-4000-8000-000000000003');

-- Dana + Morgan (phone-only)
insert into public.ideas (id, creator_id, couple_id, title, category, place_name, status, scheduled_at, completed_at, completed_by) values
 ('10000000-0000-4000-8000-000000000021', 'a0000000-0000-4000-8000-000000000004', 'c0000000-0000-4000-8000-000000000002', 'Board game cafe', 'playful', 'Dice & Drinks', 'completed', now() - interval '5 days', now() - interval '5 days', 'a0000000-0000-4000-8000-000000000004'),
 ('10000000-0000-4000-8000-000000000022', 'a0000000-0000-4000-8000-000000000004', 'c0000000-0000-4000-8000-000000000002', 'Picnic by the water', 'outdoors', null, 'idea', now() + interval '3 days', null, null);

-- Casey (stranger) published a date
insert into public.ideas (id, creator_id, couple_id, title, description, category, place_name, location, status, completed_at, completed_by, shared_at, shared_by) values
 ('10000000-0000-4000-8000-000000000031', 'a0000000-0000-4000-8000-000000000006', null, 'Night market food crawl', 'Go hungry.', 'dinner', 'Lone Fir Night Market',
  extensions.st_setsrid(extensions.st_makepoint(-122.6531, 45.5152), 4326)::extensions.geography,
  'completed', now() - interval '40 days', 'a0000000-0000-4000-8000-000000000006', now() - interval '35 days', 'a0000000-0000-4000-8000-000000000006');

-- reviews ---------------------------------------------------------------------
insert into public.reviews (id, idea_id, author_id, entered_by_id, rating, body) values
 ('20000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000003', 'a0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000001', 5, 'Golden light the whole way up.'),
 ('20000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000003', 'a0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000002', 4, 'Great, but my legs disagree.'),
 ('20000000-0000-4000-8000-000000000003', '10000000-0000-4000-8000-000000000004', 'a0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000001', 3, 'Messier than expected, in a good way.'),
 ('20000000-0000-4000-8000-000000000004', '10000000-0000-4000-8000-000000000012', 'a0000000-0000-4000-8000-000000000003', 'a0000000-0000-4000-8000-000000000003', 4, 'Quiet and lovely.'),
 ('20000000-0000-4000-8000-000000000005', '10000000-0000-4000-8000-000000000021', 'a0000000-0000-4000-8000-000000000004', 'a0000000-0000-4000-8000-000000000004', 5, 'Won two games out of three.'),
 ('20000000-0000-4000-8000-000000000006', '10000000-0000-4000-8000-000000000031', 'a0000000-0000-4000-8000-000000000006', 'a0000000-0000-4000-8000-000000000006', 5, 'Eat the dumplings first.');

-- photos (rows only; files are added with simctl/addmedia in Maestro flows)
insert into public.review_photos (id, review_id, storage_path, width, height, position, shareable) values
 ('30000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001',
  'a0000000-0000-4000-8000-000000000001/20000000-0000-4000-8000-000000000001/d0000000-0000-4000-8000-000000000001.jpg', 2000, 1500, 0, false),
 ('30000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000002',
  'a0000000-0000-4000-8000-000000000002/20000000-0000-4000-8000-000000000002/d0000000-0000-4000-8000-000000000002.jpg', 1500, 2000, 0, true);
insert into public.idea_shared_photos (idea_id, photo_id, position)
values ('10000000-0000-4000-8000-000000000003', '30000000-0000-4000-8000-000000000001', 0);


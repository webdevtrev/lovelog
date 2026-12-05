-- Your names for the demo people, applied on top of supabase/seed.sql in the LOCAL database only.
-- The seed keeps its original names because the Swift tests and Maestro flows sign in with them.
-- Safe to run repeatedly. To change a name: edit the list below; the sign-in handle is the second column.
begin;

create temp table cast_list (id uuid primary key, handle text, name text) on commit drop;
insert into cast_list values
  ('a0000000-0000-4000-8000-000000000001', 'rashmi', 'Rashmi'),   -- couple (rose)
  ('a0000000-0000-4000-8000-000000000002', 'trevor', 'Trevor'),   -- couple (teal)
  ('a0000000-0000-4000-8000-000000000003', 'ryan',   'Ryan'),     -- solo
  ('a0000000-0000-4000-8000-000000000004', 'rupsi',  'Rupsi'),    -- partner on this phone
  ('a0000000-0000-4000-8000-000000000005', null,     'Prasad'),   -- lives on Rupsi's phone, no sign-in
  ('a0000000-0000-4000-8000-000000000006', 'price',  'Price');    -- solo, has a published date

update public.profiles p set name = c.name, handle = c.handle from cast_list c where p.id = c.id;

update auth.users u set email = c.handle || '@lovelog.test'
  from cast_list c where u.id = c.id and c.handle is not null;
update auth.identities i set identity_data = jsonb_set(i.identity_data, '{email}', to_jsonb(c.handle || '@lovelog.test'))
  from cast_list c where i.user_id = c.id and c.handle is not null;

-- seeded text that mentions someone by name
update public.ideas set description = 'Trevor does not know yet.' where description = 'Sam does not know yet.';

commit;

begin;
create extension if not exists pgtap with schema extensions;
select plan(4);

-- Exactly what the app's roles may do, table by table. A new table has to be added here.
create temp view actual_tables as
  select c.relname::text collate "default" as t,
         coalesce((select string_agg(p, ', ' order by p) from unnest(array['delete','insert','references','select','trigger','truncate','update']) p
                   where has_table_privilege('authenticated', c.oid, p)), '') as privileges
  from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'v', 'm', 'p');

select results_eq(
  'select t, privileges from actual_tables order by t collate "C"',
  $$values
  ('admins', ''),
  ('app_settings', 'select'),
  ('apple_tokens', ''),
  ('blocks', 'delete, insert, select'),
  ('categories', 'select'),
  ('couples', 'select'),
  ('idea_shared_photos', 'select'),
  ('idea_views', 'select'),
  ('ideas', 'delete, insert, select'),
  ('moderation_actions', 'select'),
  ('palette_colors', 'select'),
  ('pending_reviews', 'select'),
  ('profiles', 'insert, select'),
  ('reports', 'insert, select'),
  ('review_photos', 'delete, insert, select'),
  ('reviews', 'delete, insert, select'),
  ('storage_purge_queue', '')$$,
  'authenticated holds exactly these table privileges');

-- Columns that may be updated on tables without a table-wide update grant.
select results_eq(
  $$select c.relname::text collate "default", string_agg(a.attname::text, ', ' order by a.attname::text collate "C") collate "default"
    from pg_class c join pg_attribute a on a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped
    where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'v', 'm', 'p')
      and has_column_privilege('authenticated', c.oid, a.attnum, 'update')
    group by c.relname order by c.relname::text collate "C"$$,
  $$values
  ('couples', 'dating_since, engaged_on, married_on'),
  ('ideas', 'address, category, description, location, place_name, scheduled_at, title, visibility'),
  ('profiles', 'archived, handle, name, onboarding_step'),
  ('review_photos', 'position, shareable'),
  ('reviews', 'body, rating')$$,
  'authenticated may update exactly these columns');

select is_empty(
  $$select c.relname from pg_class c, unnest(array['select','insert','update','delete','truncate','references','trigger']) p
    where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'v', 'm', 'p') and has_table_privilege('anon', c.oid, p)$$,
  'anon holds no table privileges');

select is_empty(
  $$select c.relname from pg_class c join pg_attribute a on a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped
    where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'v', 'm', 'p')
      and (has_column_privilege('anon', c.oid, a.attnum, 'select') or has_column_privilege('anon', c.oid, a.attnum, 'update'))$$,
  'anon holds no column privileges');

select * from finish();
rollback;

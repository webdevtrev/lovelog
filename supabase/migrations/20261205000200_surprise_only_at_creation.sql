-- =============================================================================
-- Love Log — surprise dates start as surprises
--   An idea can be created private, and its creator can reveal it. Once shared it
--   can't be hidden again: the partner may already have seen it.
-- =============================================================================
create or replace function public._no_rehiding_ideas()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  raise exception 'an idea your partner can see cannot become a surprise' using errcode = '23514';
end $$;

create trigger ideas_surprise_only_at_creation
  before update of visibility on public.ideas
  for each row when (old.visibility = 'shared' and new.visibility = 'private')
  execute function public._no_rehiding_ideas();
revoke execute on function public._no_rehiding_ideas() from public, anon, authenticated;

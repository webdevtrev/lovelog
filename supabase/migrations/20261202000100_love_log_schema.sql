-- =============================================================================
-- Love Log — initial schema (Supabase / Postgres 15+)
-- =============================================================================
-- Conventions
--   * Every person is a row in public.profiles. Real users have auth_user_id;
--     "partner on this phone" placeholders have managed_by instead.
--   * Couple state transitions (request, accept, claim, reopen, end) and idea
--     transitions (complete, publish, copy) go through RPC functions, not raw
--     UPDATEs, so the rules live in one place.
--   * "Needs review" and relationship stage are derived, never stored.
-- =============================================================================

create extension if not exists postgis with schema extensions;

-- -----------------------------------------------------------------------------
-- 1. Enums
-- -----------------------------------------------------------------------------
create type public.couple_status   as enum ('pending', 'accepted', 'declined', 'cancelled', 'ended');
create type public.idea_status     as enum ('idea', 'completed');
create type public.idea_visibility as enum ('private', 'shared');           -- partner-level; not exposed in MVP UI
create type public.onboarding_step as enum ('name', 'color', 'pair', 'done');
create type public.report_reason   as enum ('inappropriate_photos', 'spam', 'unsafe', 'harassment', 'other');
create type public.report_status   as enum ('open', 'actioned', 'dismissed');

-- -----------------------------------------------------------------------------
-- 2. Lookup tables (add rows, not migrations, to grow these)
-- -----------------------------------------------------------------------------
create table public.palette_colors (
  key         text primary key check (key ~ '^[a-z_]{2,20}$'),
  label       text not null,
  hex         text not null check (hex ~ '^#[0-9A-Fa-f]{6}$'),
  sort_order  smallint not null default 0,
  is_active   boolean not null default true
);

insert into public.palette_colors (key, label, hex, sort_order) values
  ('rose', 'Clay rose',   '#B15366', 1),
  ('teal', 'Harbor teal', '#2E6B66', 2);

create table public.categories (
  key         text primary key check (key ~ '^[a-z_]{2,20}$'),
  label       text not null,
  sort_order  smallint not null default 0,
  is_active   boolean not null default true
);

insert into public.categories (key, label, sort_order) values
  ('dinner',   'Dinner',   1),
  ('outdoors', 'Outdoors', 2),
  ('culture',  'Culture',  3),
  ('playful',  'Playful',  4);

-- -----------------------------------------------------------------------------
-- 3. Profiles (real users + offline-partner placeholders)
-- -----------------------------------------------------------------------------
create table public.profiles (
  id               uuid primary key default gen_random_uuid(),
  auth_user_id     uuid unique references auth.users (id) on delete cascade,
  managed_by       uuid references public.profiles (id) on delete cascade,  -- placeholder owner
  name             text not null check (char_length(btrim(name)) between 1 and 50),
  handle           text check (handle ~ '^[a-z0-9._]{2,30}$'),
  color            text not null references public.palette_colors (key),
  onboarding_step  public.onboarding_step not null default 'name',
  archived         boolean not null default false,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),

  -- exactly one kind: a real account (auth + handle) or a placeholder (managed_by, no handle)
  constraint profile_kind check (
    (auth_user_id is not null and managed_by is null)
    or (auth_user_id is null and managed_by is not null and handle is null)
  )
);

create unique index profiles_handle_key on public.profiles (lower(handle)) where handle is not null;
create index profiles_managed_by_idx on public.profiles (managed_by) where managed_by is not null;

comment on column public.profiles.managed_by is
  'Set only for an offline partner ("partner on this phone"). The managing profile can write reviews as this person until they claim it.';

-- -----------------------------------------------------------------------------
-- 4. Couples (a pairing request IS a couples row in status pending)
-- -----------------------------------------------------------------------------
create table public.couples (
  id                     uuid primary key default gen_random_uuid(),
  inviter_id             uuid not null references public.profiles (id) on delete cascade,
  invited_id             uuid not null references public.profiles (id) on delete cascade,
  status                 public.couple_status not null default 'pending',
  -- pending request that, on accept, turns the invited user into this placeholder
  claims_placeholder_id  uuid references public.profiles (id) on delete set null,
  dating_since           date,
  engaged_on             date,
  married_on             date,
  requested_at           timestamptz not null default now(),
  responded_at           timestamptz,
  ended_at               timestamptz,
  created_at             timestamptz not null default now(),
  updated_at             timestamptz not null default now(),

  constraint couple_distinct_people check (inviter_id <> invited_id),
  constraint couple_ended_at check ((status = 'ended') = (ended_at is not null)),
  constraint couple_claim_only_pending check (claims_placeholder_id is null or status = 'pending')
);

-- At most one open (pending or accepted) row per pair of people, in either direction.
create unique index couples_one_open_per_pair
  on public.couples (least(inviter_id, invited_id), greatest(inviter_id, invited_id))
  where status in ('pending', 'accepted');

create index couples_inviter_idx on public.couples (inviter_id, status);
create index couples_invited_idx on public.couples (invited_id, status);

-- Relationship stage is derived, never stored.
create or replace function public.relationship_stage(c public.couples)
returns text language sql immutable as $$
  select case
    when c.married_on is not null then 'married'
    when c.engaged_on is not null then 'engaged'
    when c.dating_since is not null then 'dating'
  end
$$;

-- -----------------------------------------------------------------------------
-- 5. Ideas (plans, lived dates, and community posts are all ideas)
-- -----------------------------------------------------------------------------
create table public.ideas (
  id              uuid primary key default gen_random_uuid(),
  creator_id      uuid not null references public.profiles (id) on delete cascade,
  couple_id       uuid references public.couples (id) on delete set null,   -- null = solo
  title           text not null check (char_length(btrim(title)) between 1 and 120),
  description     text check (char_length(description) <= 2000),
  category        text references public.categories (key),
  place_name      text check (char_length(place_name) <= 120),
  address         text check (char_length(address) <= 300),
  location        extensions.geography (point, 4326),
  status          public.idea_status not null default 'idea',
  scheduled_at    timestamptz,
  completed_at    timestamptz,
  completed_by    uuid references public.profiles (id) on delete set null,
  visibility      public.idea_visibility not null default 'shared',
  shared_at       timestamptz,                                              -- community publish
  shared_by       uuid references public.profiles (id) on delete set null,
  origin_idea_id  uuid references public.ideas (id) on delete set null,     -- copied from community
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),

  constraint idea_completed_fields check ((status = 'completed') = (completed_at is not null)),
  constraint idea_publish_requires_completed check (shared_at is null or status = 'completed'),
  constraint idea_shared_by_pairs check ((shared_at is null) = (shared_by is null)),
  constraint idea_not_own_origin check (origin_idea_id is null or origin_idea_id <> id)
);

create index ideas_couple_idx    on public.ideas (couple_id, status, scheduled_at) where couple_id is not null;
create index ideas_solo_idx      on public.ideas (creator_id, status, scheduled_at) where couple_id is null;
create index ideas_shared_idx    on public.ideas (shared_at desc) where shared_at is not null;
create index ideas_shared_geo    on public.ideas using gist (location) where shared_at is not null;
create index ideas_origin_idx    on public.ideas (origin_idea_id) where origin_idea_id is not null;

-- -----------------------------------------------------------------------------
-- 6. Reviews (one per person per idea; independent, never merged)
-- -----------------------------------------------------------------------------
create table public.reviews (
  id             uuid primary key default gen_random_uuid(),
  idea_id        uuid not null references public.ideas (id) on delete cascade,
  author_id      uuid not null references public.profiles (id) on delete cascade,   -- whose review
  entered_by_id  uuid not null references public.profiles (id) on delete cascade,   -- whose phone
  rating         smallint not null check (rating between 1 and 5),
  body           text check (char_length(body) <= 2000),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),

  constraint reviews_one_per_person unique (idea_id, author_id)
);

create index reviews_author_idx on public.reviews (author_id);

comment on column public.reviews.entered_by_id is
  'Differs from author_id when an offline partner reviewed on someone else''s phone ("written on Riley''s phone").';

create table public.review_photos (
  id            uuid primary key default gen_random_uuid(),
  review_id     uuid not null references public.reviews (id) on delete cascade,
  storage_path  text not null unique,           -- bucket object path, e.g. review-photos/<profile>/<uuid>.jpg
  width         integer check (width > 0),
  height        integer check (height > 0),
  position      smallint not null default 0,
  created_at    timestamptz not null default now()
);

create index review_photos_review_idx on public.review_photos (review_id, position);

-- Which review photos (from either partner) were chosen when publishing.
create table public.idea_shared_photos (
  idea_id   uuid not null references public.ideas (id) on delete cascade,
  photo_id  uuid not null references public.review_photos (id) on delete cascade,
  position  smallint not null default 0,
  primary key (idea_id, photo_id)
);

-- -----------------------------------------------------------------------------
-- 7. Community: views, reports, blocks
-- -----------------------------------------------------------------------------
create table public.idea_views (
  idea_id          uuid not null references public.ideas (id) on delete cascade,
  viewer_id        uuid not null references public.profiles (id) on delete cascade,
  first_viewed_at  timestamptz not null default now(),
  primary key (idea_id, viewer_id)                 -- unique viewers, not raw hits
);

create table public.reports (
  id           uuid primary key default gen_random_uuid(),
  idea_id      uuid not null references public.ideas (id) on delete cascade,
  reporter_id  uuid not null references public.profiles (id) on delete cascade,
  reason       public.report_reason not null,
  note         text check (char_length(note) <= 1000),
  status       public.report_status not null default 'open',
  created_at   timestamptz not null default now(),
  resolved_at  timestamptz,
  constraint reports_one_per_reporter unique (idea_id, reporter_id)
);

create index reports_open_idx on public.reports (created_at) where status = 'open';

-- "Block Ava & Noah" inserts one row per member of that couple.
create table public.blocks (
  blocker_id  uuid not null references public.profiles (id) on delete cascade,
  blocked_id  uuid not null references public.profiles (id) on delete cascade,
  created_at  timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  constraint blocks_not_self check (blocker_id <> blocked_id)
);

-- -----------------------------------------------------------------------------
-- 8. updated_at bookkeeping
-- -----------------------------------------------------------------------------
create or replace function public.touch_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end $$;

create trigger profiles_touch before update on public.profiles for each row execute function public.touch_updated_at();
create trigger couples_touch  before update on public.couples  for each row execute function public.touch_updated_at();
create trigger ideas_touch    before update on public.ideas    for each row execute function public.touch_updated_at();
create trigger reviews_touch  before update on public.reviews  for each row execute function public.touch_updated_at();

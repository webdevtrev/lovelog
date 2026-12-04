-- Set every table privilege for the app's roles explicitly, instead of relying on the
-- environment's default privileges (they differ between Supabase versions).
-- RLS still decides which rows; these grants decide which operations and columns.

revoke all on all tables in schema public from anon, authenticated;

grant select on public.app_settings to authenticated;
grant select, insert, delete on public.blocks to authenticated;
grant select on public.categories to authenticated;
grant select on public.couples to authenticated;
grant select on public.idea_shared_photos to authenticated;
grant select on public.idea_views to authenticated;
grant select, insert, delete on public.ideas to authenticated;
grant select on public.moderation_actions to authenticated;
grant select on public.palette_colors to authenticated;
grant select on public.pending_reviews to authenticated;
grant select, insert on public.profiles to authenticated;
grant select, insert on public.reports to authenticated;
grant select, insert, delete on public.review_photos to authenticated;
grant select, insert, delete on public.reviews to authenticated;

grant update (dating_since, engaged_on, married_on) on public.couples to authenticated;
grant update (title, description, category, place_name, address, location, scheduled_at, visibility) on public.ideas to authenticated;
grant update (name, handle, onboarding_step, archived) on public.profiles to authenticated;
grant update (position, shareable) on public.review_photos to authenticated;
grant update (rating, body) on public.reviews to authenticated;

# Moderation runbook

Love Log's community (Discover) holds user-generated content, so App Review guideline 1.2 requires report, block and a working moderation path. The admin site (`admin/`) is the tool; this is the routine.

## Cadence

- **Beta:** check the report queue daily.
- **After launch:** within 24 hours of any report, every day.
- Check the Health page weekly (photo purge backlog should be near zero).

## What happens automatically

- Any person can report or block from the ··· menu on a community idea.
- Three open reports from different people hide the idea from the community until you act (setting: `app_settings.report_auto_hide_threshold`).
- The couple who posted it still sees their own memory.

## Decisions

| Situation | Action |
| --- | --- |
| Harmless, reported by mistake or disagreement | **Restore** (reports dismissed) |
| Spam, ads, inappropriate photos, unsafe or hateful content | **Remove** (unpublished and can't be re-published) |
| Repeated removals from the same person, or anything clearly malicious | **Remove**, then **Suspend** (they can't publish; everything they shared leaves the community) |
| Anything illegal or involving a minor | Remove, suspend, preserve the report, and follow the legal reporting requirements that apply |

Add a short note to every action; the log keeps it.

## Becoming an admin

Run once in the SQL editor of each project (dev and prod), with your own profile id:

```sql
insert into public.admins (profile_id) values ('<your profile id>');
```

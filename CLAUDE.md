# Love Log — instructions for Claude Code

Love Log is a native iOS app (SwiftUI, iOS 26+) on Supabase that helps couples, or one person on their own, plan dates, mark them lived, review them independently and keep the memories. Read this whole file at the start of every session.

## Where everything is

| What | Path | If it's missing |
| --- | --- | --- |
| Build plan (phases, task IDs, stack, testing, release) | `docs/build-plan.md` | Ask Trevor for the latest export |
| Data model and the rule each RPC enforces | `docs/data-model.md` | Ask Trevor |
| Database migrations (the real contract) | `supabase/migrations/` | Task P0.3 copies them in from Trevor's `love-log-db` files |
| Mockup index | `docs/design/README.md` | Ask Trevor |
| Mockup images and markup | `docs/design/screens/*.png`, `docs/design/src/*.html` | Ask Trevor to re-export them |
| Original outline (background only) | `docs/outline.md` | Not required |
| Sign in with Apple setup checklist | `docs/apple-signin.md` | Ask Trevor |
| Moderation runbook | `docs/moderation.md` | Ask Trevor |
| Supabase CLI commands and the test-user switcher (`scripts/dev/as.sh`) | `docs/dev-commands.md` | Ask Trevor |
| Task workflow command | `.claude/commands/task.md` (`/task <id>`) | Follow "How to work a task" below |

Live versions (Trevor can open these; you can't): build plan https://claude.ai/artifact/NPh5pUKNivgqywq4BZFkXx, mockups https://claude.ai/artifact/YGdCnWPaVCd5hXNsfXdyMJ.

## Sources of truth (in this order)

1. `docs/build-plan.md`: phases, task IDs, scope, stack, testing, release.
2. `docs/data-model.md`: the database, every RPC and the rule each one enforces. The SQL in `supabase/migrations/` is the real contract.
3. `docs/design/README.md` + `docs/design/screens/*.png`: mockups for every screen. Open the matching PNG before building or changing a screen. Where a mockup and the plan disagree, the plan wins.
4. `docs/outline.md`: original product outline. Background only; the plan and data model override it.

If something isn't covered, ask Trevor before inventing behavior.

## Product rules (never break these)

- Solo-first. Everything works for one person; pairing is optional and never nagged.
- No streaks, countdown pressure, guilt nudges or engagement tricks. No push notifications in 1.0.
- A partner can live "on this phone" (an offline profile) and later claim it. Only the review flow acts as them.
- Reviews are independent: a partner's review stays hidden until you've saved yours, and ratings are never averaged inside a couple.
- Partners never share a color. Person colors are rose and teal for now (more may come); gold is never a person color.
- Primary buttons, links and the active tab use the signed-in person's color. Destructive actions use `#B42318`.
- Unpairing archives shared history read-only and hidden for both; re-pairing reopens it. It is only reachable through Us → Past relationships: nothing else (tabs, widgets, Siri, prompts) ever surfaces it. Nothing is ever split or copied.
- Community sharing is explicit, per memory, and reversible. Report and block must work wherever community content appears.

## Architecture rules

- Views never call Supabase. Feature stores (`@Observable @MainActor`) call `Data/API/*`; one function per RPC or query, typed models in, `AppError` out.
- State changes between people go through RPCs (pairing, complete, publish, copy, block, delete account). Never replicate those rules in Swift.
- `SessionStore` is the only global state. Everything else is per-feature store state with `Loadable<T>`, fetch-on-appear (60 s staleness) and pull-to-refresh.
- Mutations declare what they make stale (completing an idea → Plan, Review, tab dot).
- Colors always come from profiles, never cached on ideas.
- Every tappable element has an `accessibilityIdentifier` and a VoiceOver label.
- Photos: `PhotosPicker` → ImageIO downsample to 2000 px, JPEG 0.75, metadata dropped → upload to `<author_id>/<review_id>/<uuid>.jpg` → insert `review_photos`. Display through Nuke with the storage path as cache key.
- Outside packages are limited to `supabase-swift`, Nuke and `swift-snapshot-testing` (tests). Ask before adding any other.

## Never

- Never edit a migration that has been applied. Add a new one.
- Never hand-edit `ios/*.xcodeproj`. Change `ios/project.yml` and run `xcodegen generate`.
- Never commit `ios/Config/Dev.xcconfig`, `ios/Config/DevHosted.xcconfig`, `ios/Config/Prod.xcconfig`, `.env` files or any service-role key.
- Never use the service-role key in the app or the admin site.
- Never connect the Supabase MCP to the prod project, and never run `supabase db push` against prod. Trevor does that after reading the migrations.
- Never ship the debug test sign-in in a release build.

## How to work a task

1. Use one task ID per session and per PR (for example `P2.6`). The `/task` command runs this workflow.
2. Read the task, its phase's "Done when" line, the relevant parts of `docs/data-model.md` and the mockup.
3. Start in plan mode and get Trevor's approval before writing code.
4. Database changes are test-first: write the pgTAP test, watch it fail, then write the migration.
5. For any iOS 26/27 API (Liquid Glass, App Intents, WidgetKit, Foundation Models), check Apple's current docs through the Xcode MCP before writing code.
6. Before calling a task done: build, run every relevant test, run the phase's Maestro flows if they exist yet, and screenshot each changed screen in the simulator for Trevor.
7. Flag every migration, RLS policy or RPC change at the top of your summary. Trevor reviews those personally.
8. Commit messages start with the task ID: `P2.6: photo pipeline`.

If a build or concurrency error survives two fix attempts, stop and explain it instead of looping.

## Commands

```sh
# Database
supabase start                      # local Postgres, Auth, Storage, Edge runtime
supabase db reset                   # re-run every migration + seed.sql
supabase test db                    # pgTAP suite in supabase/tests
supabase functions serve            # Edge Functions locally

# iOS (after P0.6 creates the project)
cd ios && xcodegen generate
xcodebuild test -project ios/LoveLog.xcodeproj -scheme LoveLog-Dev \
  -destination 'platform=iOS Simulator,name=iPhone 17'

# End-to-end
maestro test maestro/flows

# Admin (after A.1)
cd admin && npm run dev
```

Adjust the simulator name to one that exists (`xcrun simctl list devices`).

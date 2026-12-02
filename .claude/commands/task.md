---
description: Work one Love Log build-plan task (e.g. /task P0.4)
argument-hint: <task id, e.g. P2.6>
---

Work task **$ARGUMENTS** from `docs/build-plan.md`. One task per session and per PR.

1. Read `CLAUDE.md`, the task, its phase's "Done when" line, the relevant parts of `docs/data-model.md`, and the matching mockup in `docs/design/screens/` (the plan wins over the mockup).
2. Plan first and get Trevor's approval before writing code. List files to create or change, tests, and any steps that need Trevor (Apple portal, Supabase dashboard, secrets).
3. Database changes are test-first: write the pgTAP test, watch it fail, then write the migration. Never edit an applied migration.
4. For any iOS 26/27 API, check Apple's current docs through the Xcode MCP before writing code.
5. Before calling it done: build, run every relevant test, run the phase's Maestro flows if they exist, and screenshot each changed screen in the simulator.
6. Put any migration, RLS policy or RPC change at the top of the summary.
7. Commit message starts with the task ID, e.g. `P2.6: photo pipeline`. Then stop for review.

If a build or concurrency error survives two fix attempts, stop and explain instead of looping.

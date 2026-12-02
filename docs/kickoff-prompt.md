# Kickoff prompt for the first Claude Code session

Paste this into Claude Code from the repo root, in plan mode.

---

You're starting work on Love Log. Before writing any code:

1. Read `CLAUDE.md`, then `docs/build-plan.md`, `docs/data-model.md` and `docs/design/README.md` in full. Skim `docs/outline.md` for background, and every migration in `supabase/migrations/`.

2. Tell me in a few lines what the app is, which rules you consider non-negotiable, and anything in those docs that looks contradictory or underspecified. Don't paper over gaps; list them.

3. Check my machine and report what's missing, with the install command for each:
   - Xcode 27 and its command-line tools (`xcodebuild -version`)
   - XcodeGen, Supabase CLI, Maestro, Node.js 20+, Docker (for `supabase start`)
   - the MCP servers from Building with Claude Code in the plan (`claude mcp list`): `xcode` (needs external agents turned on in Xcode → Settings → Intelligence), `XcodeBuildMCP`, and the Supabase MCP on my dev project, read-only

4. Check every file listed under "Where everything is" in `CLAUDE.md` exists, and tell me which are missing. Then, if the migrations are in place, bring the database up locally: `supabase init` (keep existing `supabase/` files), `supabase start`, `supabase db reset`. Report any migration error with the file and line, and stop there if one fails. Don't edit the migrations to make them pass; explain the problem first.

5. Then plan Phase 0 from `docs/build-plan.md`, in task order. `CLAUDE.md` and the docs already exist; everything else in Phase 0 is yours to plan. For each task (P0.1–P0.11), give the files you'll create or change, the tests you'll write, and which steps need me (Apple portal, Supabase dashboard, secrets).

6. Wait for my approval. After that, work one task at a time with `/task <id>`, starting with P0.4, and stop after each task for me to review.

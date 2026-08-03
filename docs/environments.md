# Environments (LL-001)

Backend is **Supabase** (Postgres + Auth + Storage). This document is the single
source of truth for which project is which and how to link the CLI.

## Environment strategy

The backlog (LL-001) calls for two projects, `love-log-dev` and `love-log-prod`.
Current decision: **single project for now** — we use one Supabase project as
**dev** and defer creating **prod** until the Phase 6 cutover (LL-066). All schema
work happens as migrations in `supabase/migrations/` and is applied to dev via
`supabase db push`; prod will receive the same reviewed migration set at cutover.

| Environment | Status | Project name | Project ref | API URL |
|-------------|--------|--------------|-------------|---------|
| dev  | **active** | Love Log | `vwdgxmmhfisefsbvepig` | `https://vwdgxmmhfisefsbvepig.supabase.co` |
| prod | **deferred → LL-066** | `love-log-prod` (to create) | — | — |

> The dev project is currently empty (schema was reset — see git history). LL-002
> onward will rebuild it as migrations.

### Keys

- **dev anon key** (legacy JWT, public client key by design — safe to ship in the
  app binary; RLS is what protects data, not key secrecy):
  `eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InZ3ZGd4bW1oZmlzZWZzYnZlcGlnIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NTc3MDMyNTIsImV4cCI6MjA3MzI3OTI1Mn0.iPGo3RfRu2Lx9k7diteJcGsw09aj3R9SI8eWfX_19KQ`
- The **service_role** key and DB password are secrets — never commit them, never
  put them in the app. Read them from the Supabase dashboard when needed.

## Linking the CLI (one-time, per developer)

The CLI is installed via Homebrew (`brew install supabase/tap/supabase`). Linking
requires an interactive login, so run these yourself:

```bash
supabase login                              # opens a browser to authorize the CLI
supabase link --project-ref vwdgxmmhfisefsbvepig
```

`supabase link` writes the ref into `supabase/.temp/` (gitignored), so it stays out
of version control. After linking, from a fresh clone:

```bash
supabase db push        # applies supabase/migrations/ to the linked (dev) project
```

## iOS app config

The app reads its Supabase URL + anon key from an xcconfig that is **gitignored**
(`Config*.xcconfig`); only `Config.example.xcconfig` is committed as a template.
Wiring xcconfig → Info.plist → `SupabaseClientProvider` is handled in **LL-013**.
Until then, `SupabaseClientProvider.swift` holds the dev values directly.

## Prod checklist (do at LL-066, not before)

- [ ] Create `love-log-prod` (I can create it via the cost-confirmed MCP flow when
      you're ready, or you create it in the dashboard).
- [ ] Enable **daily database backups** on prod.
- [ ] Configure prod Sign in with Apple credentials (LL-012 doc).
- [ ] Create prod Storage buckets + policies (LL-011).
- [ ] Apply the full reviewed migration set: `supabase db push` against prod.
- [ ] Set the prod xcconfig; verify dev keys are absent from the release binary.

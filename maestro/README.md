# Maestro flows

Flows live in `maestro/flows/` (numbered like the ten in `docs/build-plan.md`; `00-smoke.yaml` is the Phase 0 stand-in for flow 1). They run against the **local** Supabase stack with the demo seed:

```sh
supabase start && supabase db reset        # seed loads here
xcodebuild build -project ios/LoveLog.xcodeproj -scheme LoveLog-Dev -destination 'id=<simulator id>'
xcrun simctl install <simulator id> <DerivedData>/Build/Products/Debug-Dev-iphonesimulator/LoveLog.app
maestro --device <simulator id> test -e SUPABASE_ANON_KEY=<local anon key> maestro/flows
```

- Launch with `arguments: { uiTestUser: jordan }` to sign in as a seeded person (debug builds only; see `ios/LoveLog/App/DebugSignIn.swift`).
- Flows change data, so run `supabase db reset` between full runs.
- Inside a flow the second person acts through `runScript: ../partner/partner.js` (flows 3-5 and 7); it needs the `-e SUPABASE_ANON_KEY` above.
- `maestro/partner/partner.mjs` plays the second person (invite, respond, review, reset) through the same API the app uses. It refuses to run against a hosted project.
- Flows 8 and 9 need a simulator location: `xcrun simctl location booted set 45.5152,-122.6784`. Flow 10 needs `supabase functions serve`.
- Xcode's accessibility audit runs with `xcodebuild test -project ios/LoveLog.xcodeproj -scheme LoveLog-Audit` (same seed).
- CI does not run these flows (no Docker on GitHub's Apple silicon runners); run them locally.
- **pgTAP needs an empty database:** use `supabase db reset --no-seed` before `supabase test db`, then `supabase db reset` again to get the demo data back.

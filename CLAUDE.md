# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

Lovelog is a native iOS app built with SwiftUI. It targets **iOS 26.0** (Swift 5.0) and uses **Supabase** (via the `supabase-swift` SPM package) as its backend for auth and data. The project is in an early, freshly-reset state — much of the auth/onboarding/partner scaffolding referenced in git history was intentionally stripped back (commit `f5d9508`, "resets application for a cleaner start"), so expect stubs like an empty `RootView` body.

## Build, run, and test

There is no shared scheme checked in; the scheme is `Lovelog` (lives in per-user `xcuserdata`). Use the iOS Simulator for a `generic/platform=iOS Simulator` destination.

```bash
xcodebuild -project Lovelog.xcodeproj -scheme Lovelog -destination 'platform=iOS Simulator,name=iPhone 16' build
```

Run all tests:

```bash
xcodebuild -project Lovelog.xcodeproj -scheme Lovelog -destination 'platform=iOS Simulator,name=iPhone 16' test
```

Run a single test (unit tests use the **Swift Testing** framework — `import Testing`, `@Test`, `#expect` — not XCTest):

```bash
xcodebuild -project Lovelog.xcodeproj -scheme Lovelog -destination 'platform=iOS Simulator,name=iPhone 16' -only-testing:LovelogTests/LovelogTests/example test
```

- `LovelogTests` — unit tests (Swift Testing).
- `LovelogUITests` — UI tests (XCTest / XCUIApplication).

Prefer running/inspecting the app through the iOS Simulator tooling rather than asking the user to check.

## Architecture

- **Entry point:** `Lovelog/LovelogApp.swift` (`@main LoveLogApp`) renders a single `RootView`. `RootView` is intended to be the top-level router that decides which screen to show based on auth state — it is currently an empty stub to fill in.
- **Backend access:** `Lovelog/SupabaseClientProvider.swift` exposes a single global `let supabase = SupabaseClient(...)`. Use this shared instance everywhere rather than constructing new clients.
- **Auth:** Sign in with Apple is enabled (`Lovelog/Lovelog.entitlements`). The app registers the `lovelog://` URL scheme (`Info.plist`) for OAuth redirect callbacks.
- **Views** live under `Lovelog/Views/`.

## Conventions & notes

- The Supabase URL and anon key are hardcoded in `SupabaseClientProvider.swift`. The anon key is a public client key by design, but treat the URL/key as the single source of backend config.
- Bundle identifier: `webdevtrev.Lovelog`. Signing is automatic (team `6ZF4B2HB26`).
- New Swift files must be added to the Xcode project's target membership (`project.pbxproj`) to compile — creating a `.swift` file on disk alone is not enough.

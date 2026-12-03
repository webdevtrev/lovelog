# Sign in with Apple setup (P0.10, P1.1, P1.5)

Do these yourself; Claude Code can't log in to Apple or Supabase dashboards. Check each step against Apple's and Supabase's current docs, since portal screens change.

## Confirmed values (2026-12-02)

| Item | Value |
| --- | --- |
| Team ID | `6ZF4B2HB26` |
| App bundle ID (App ID) | `webdevtrev.Lovelog`: Sign in with Apple and App Groups enabled |
| App Group | `group.com.webdevtrev.lovelog` |
| Services ID (web/OAuth only, unused by the native app) | `com.webdevtrev.lovelog` |
| Sign in with Apple key | Key ID `DDCF7X2GBF`; Apple no longer offers the download, so the `.p8` must already be on your machine |
| Supabase dev project | `uwwylqjbdbnwkuynskrt` |

Supabase dashboard (Authentication → Providers → Apple), dev project:
- Enabled: on
- Client IDs: `webdevtrev.Lovelog,com.webdevtrev.lovelog` (native bundle ID first)
- Secret Key (for OAuth): leave empty. It is only needed for web/OAuth sign-in, and the native app uses `signInWithIdToken`.

## Apple Developer portal

- [ ] Paid Apple Developer Program membership.
- [ ] **App ID** for the app (`webdevtrev.Lovelog`) with **Sign in with Apple** and **App Groups** enabled.
- [ ] **App Group** (for example `group.com.webdevtrev.lovelog`), used by the app and the widget extension.
- [ ] **Widget extension App ID** (for example `webdevtrev.Lovelog.widgets`) with the same App Group.
- [ ] **Sign in with Apple key** (.p8): note the **Key ID** and your **Team ID**. Store the .p8 in a password manager; never commit it.
- [ ] A **Services ID** only if you also want web sign-in (the admin site can use magic links instead).

## Supabase (dev and prod)

- [ ] Authentication → Providers → Apple: enable it and add the app's bundle ID under client IDs so native `signInWithIdToken` is accepted.
- [ ] Edge Function secrets for token storage and revocation (P1.1, P1.5): `APPLE_TEAM_ID`, `APPLE_KEY_ID`, `APPLE_CLIENT_ID` (`webdevtrev.Lovelog`), `APPLE_PRIVATE_KEY` (.p8 contents). Set them with `supabase secrets set`.

## App side (Claude builds this)

- Random nonce, SHA-256 hashed into the Apple request; raw nonce sent to `signInWithIdToken`.
- Save Apple's full name on the first sign-in only (Apple never sends it again).
- Send the authorization code to the store-token Edge Function, which exchanges it for Apple's refresh token and saves it in `apple_tokens` (service-only).
- On account deletion, the revoke Edge Function revokes that token with Apple before `delete_my_account()` runs.

## Notes for App Review

- Sign in with Apple is the only login, which guideline 4.8 allows.
- Give reviewers steps for a seeded demo couple (see the Release section of the build plan).

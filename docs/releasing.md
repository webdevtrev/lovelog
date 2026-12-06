# Versions and TestFlight builds

Every build carries three things, and the About screen shows all of them (Us → About):

| What | Where it comes from | Example |
| --- | --- | --- |
| **Version** | `MARKETING_VERSION` in `ios/project.yml`. Bumped by hand at a release. | `1.0.0` |
| **Build number** | Stamped at build time: `CI_BUILD_NUMBER` on Xcode Cloud, otherwise the number of commits on the checked-out branch. Only goes up along `main`. | `412` |
| **Commit** | Stamped at build time: the short git SHA, plus "uncommitted changes" if the tree was dirty. | `abc1234` |

About reads `Love Log 1.0.0 (412)`, then `Release · abc1234`, then the backend (`local stack`, or the hosted host). Tap that line to copy
`Love Log 1.0.0 (412) · Release · abc1234 · <backend>` into a bug report. TestFlight shows the same version and build number.

Each PR that changes what a person sees adds a line to **Unreleased** in `CHANGELOG.md`.

## What would this checkout build?

```sh
scripts/dev/version.sh
# Version  1.0.0 (build 412, commit count)
# Commit   abc1234 on main
# Last tag v0.1.0
```

## Check you are testing the right build

1. On the machine that uploaded it: `scripts/dev/version.sh` on `main` at the commit you meant to ship.
2. In TestFlight, the build is listed as `1.0.0 (412)`. The number must match.
3. In the app: Us → About. The commit must match `git rev-parse --short=7 <commit>`, and it must not say "uncommitted changes" or "Debug".
4. If they disagree, delete the install and install the build TestFlight lists as newest.

## Cutting a TestFlight build

- **Upload from `main` only.** The build number is the commit count, which only increases along `main`. A build from an older branch could have a lower number than one TestFlight already has, and TestFlight rejects it.
- **Same version, new build:** just upload again. Every commit has its own build number.
- **New version:** move the **Unreleased** entries in `CHANGELOG.md` under a `## 1.0.1 — <date>` heading, edit `MARKETING_VERSION` in `ios/project.yml`, commit `R.x: version 1.0.1`, then tag it. The changelog entry is also your TestFlight "What to test" text:
  ```sh
  git tag v1.0.1 && git push origin v1.0.1
  ```
  The Xcode Cloud workflow (R.4) archives on `v*` tags. Until it exists, archive from Xcode on the tagged commit.
- **Versions:** App Store Connect already has `1.0.0` (builds 1 and 2 were uploaded before build numbers were automatic), so the beta stays on the `1.0.0` train: every TestFlight build is `1.0.0 (N)` with a higher N. Once `1.0.0` ships to the App Store, bump the last number for fixes and the middle one for feature drops. Never go back to a lower version than one already in Connect.

## How the stamp works

`ios/scripts/stamp_version.sh` is a build phase on the app target. It reads `scripts/dev/version.sh --env` and writes `CFBundleVersion`,
`LoveLogGitCommit` and `LoveLogGitDirty` into the built app's Info.plist, so nothing is committed per build. CI builds `Release-Dev` and fails
if those keys aren't stamped. CI checks out the full history; a shallow clone would give a too-low build number (`version.sh` says so).

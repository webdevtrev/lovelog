# Dev commands: Supabase and the test-user switcher

Everything here runs against the **local** stack. Never point any of it at the hosted project (see "Never" in `CLAUDE.md`).
Run commands from the repo root. On this machine Docker is OrbStack, and its `docker` command is not on the default PATH, so
`supabase start` fails with "docker: command not found" until you set **both** of these in the terminal (they last for that
terminal window only; put them in `~/.zshrc` to make them permanent). OrbStack must be running (`open -a OrbStack`).

```sh
export PATH="$HOME/.orbstack/bin:$PATH"
export DOCKER_HOST=unix://$HOME/.orbstack/run/docker.sock
```

`scripts/dev/as.sh` sets these itself and starts OrbStack and Supabase if needed, so `as.sh` is the easiest way to bring the stack up.

## Supabase CLI (version pinned in `.github/workflows/ci.yml`)

Full reference: `supabase --help`, `supabase <command> --help`, https://supabase.com/docs/reference/cli/introduction

| Command | What it does here |
| --- | --- |
| `supabase start` / `supabase stop` | Start or stop the local Postgres, Auth, Storage and Edge runtime. Stop it when you are done: the containers take a lot of disk. |
| `supabase status -o env` | Local API URL and keys. `ANON_KEY` is what Maestro flows need (`-e SUPABASE_ANON_KEY=...`). |
| `supabase db reset` | Drop the local database, re-run every migration, then `supabase/seed.sql`. Needed between full Maestro runs. |
| `supabase db reset --no-seed` | Same, with an **empty** database. Required before the pgTAP suite (the seed's handles collide with the tests). Run a plain `db reset` afterwards to get the demo data back. |
| `supabase test db` | Run every pgTAP file in `supabase/tests/database/` (see its README). |
| `supabase migration new <name>` | Create an empty, timestamped file in `supabase/migrations/`. Never edit a migration that has been applied; add a new one. |
| `supabase functions serve` | Serve the Edge Functions locally (flow 10 needs it). |
| `supabase db lint` | Lint the local schema's functions. |

Not for the agent or for routine work: `supabase link`, `supabase db push` and anything else that touches the hosted project. Trevor does those after reading the migrations.

**After `db reset`, wait for sign-in to work before launching the app or a flow.** Auth takes a few seconds to come up, and an early launch shows "Something went wrong". Poll until this returns `200`:

```sh
KEY=$(supabase status -o env | grep ^ANON_KEY | cut -d'"' -f2)
curl -s -o /dev/null -w '%{http_code}' -H "apikey: $KEY" -H 'Content-Type: application/json' \
  -d '{"email":"jordan@lovelog.test","password":"password123"}' \
  "http://127.0.0.1:54321/auth/v1/token?grant_type=password"
```

(Use `rashmi@` instead of `jordan@` if you have run `as.sh` since the last reset; see below.)

## Building the app: `scripts/dev/build.sh`

```sh
scripts/dev/build.sh            # generate the project, build LoveLog-Dev, install on the simulator
scripts/dev/build.sh rashmi     # the same, then start the local backend and launch as Rashmi
SIM_NAME="iPhone 17" scripts/dev/build.sh    # a different simulator
NO_GEN=1 scripts/dev/build.sh                # skip `xcodegen generate`
```

It runs `xcodegen generate`, builds, installs the app, and (with a user name) hands off to `as.sh`, which starts OrbStack and Supabase if needed. A build failure prints the compiler errors and the log path.

By hand: open `ios/LoveLog.xcodeproj` in Xcode, pick the **LoveLog-Dev** scheme and a simulator, press Cmd+R. The Dev build reads `ios/Config/Dev.xcconfig`, which is gitignored: copy `ios/Config/Example.xcconfig` to it and fill it in. Never hand-edit the `.xcodeproj`; change `ios/project.yml` and regenerate.

`scripts/dev/version.sh` prints the version, build number and commit this checkout would build (see `docs/releasing.md`).

## Switching test users: `scripts/dev/as.sh`

Relaunches the **debug** app on the simulator already signed in as a demo person, without rebuilding.

```sh
scripts/dev/as.sh              # no argument: prints the list of users
scripts/dev/as.sh rashmi       # relaunch as Rashmi
SIM_NAME="iPhone 17" scripts/dev/as.sh ryan   # a different simulator (default: iPhone 17 Pro)
```

Before first use, build and run the app once from Xcode (`LoveLog-Dev` scheme) so it is installed. The script then:

1. boots the simulator and opens it;
2. starts OrbStack and `supabase start` if the local stack is not up;
3. runs `scripts/dev/names.sql` to put your names on the demo people (see below);
4. relaunches `webdevtrev.Lovelog` with `-uiTestUser <name>`, which signs in as `<name>@lovelog.test` with password `password123`, using in-memory auth storage (nothing in the Keychain). That code is `ios/LoveLog/App/DebugSignIn.swift`, and it is compiled out of Release builds.

### The users and what each one has

All start from `supabase/seed.sql`. Dates are relative to the day you reset the database.

| Name | Status | What you will see |
| --- | --- | --- |
| `rashmi` | Paired with Trevor (rose), together about 400 days; has dating-since and engaged dates | The fullest account. Plan: "Dinner at the pasta place" (scheduled in a week), "Kayak on the river", and a private **surprise** idea, "Surprise weekend away", that Trevor cannot see. Memories: "Sunset hike at Powell Butte" (lived, both reviewed, published, one of her photos not yet allowed for sharing) and "Pottery class" (lived, only she has reviewed, so Trevor's review is pending for him). |
| `trevor` | Paired with Rashmi (teal) | The same shared couple history from the other side. Cannot see the surprise idea. Has the pottery class and the sunset hike photo that he allowed Rashmi's side to publish. Good for "partner hasn't reviewed yet" and independent-review behaviour. |
| `ryan` | Solo (rose) | "Farmers market and coffee" planned, "Solo museum afternoon" lived with a review. No partner: tests the solo-first paths and pairing prompts. |
| `rupsi` | Has a partner **on this phone** (rose) | Prasad (teal) has no account and lives on Rupsi's phone. Shared history: "Board game cafe" (lived, reviewed) and "Picnic by the water" (scheduled in three days). Tests the offline partner and claim flows, and reviewing as the phone partner. |
| `price` | Solo (teal) | Has published "Night market food crawl" to the community, so it appears in Discover for the others. Tests being a stranger whose date others copy, and report/block from the other side. |
| `admin` | Moderator, unpaired (rose) | Listed in `public.admins`. Tests the moderation RPCs and what a moderator can and cannot see. |
| `new` | A brand-new account every time | No profile, so it starts at onboarding. A fresh `new-xxxxxxxx@lovelog.test` is created on each launch. |
| `apple` | No test sign-in | Launches the app without `-uiTestUser`, so you sign in with real Sign in with Apple. |

Everyone's password is `password123`.

### Why the names differ from the seed (read this before running Maestro or tests)

The seed keeps its original names, and the Swift tests and Maestro flows sign in with them. `names.sql` renames the people **in the local database only**, and `as.sh` runs it every time:

| `as.sh` name | Seed name (what tests and flows use) |
| --- | --- |
| `rashmi` | `jordan` |
| `trevor` | `sam` |
| `ryan` | `riley` |
| `rupsi` | `dana` |
| Prasad (no sign-in) | Morgan |
| `price` | `casey` |
| `admin` | `admin` |

Consequences:

- After `as.sh`, `jordan@lovelog.test` no longer exists. **Run `supabase db reset` before the Maestro flows or the Swift tests that use the database**, which restores the seed names.
- After any `db reset`, the next `as.sh` run renames them again.
- To change a name, edit `scripts/dev/names.sql` (second column is the sign-in name, third is the display name). It is safe to run repeatedly.
- Maestro flows launch with `arguments: { uiTestUser: jordan }` directly and do not use `as.sh`.

### Changes the script makes

It only edits the local database (profile names, handles, auth emails and one line of seeded text). Any data you create while signed in as someone stays until the next `supabase db reset`.

## Other pieces

- `maestro/README.md`: running the end-to-end flows, and `maestro/partner/` which plays the second person.
- `supabase/tests/database/README.md`: the pgTAP suite and how to write a test.

#!/usr/bin/env bash
# Relaunch Love Log on the simulator as a test user (debug builds, local Supabase).
# Build and run the app from Xcode once first; after that this switches users without rebuilding.
set -euo pipefail

users="rashmi  paired with Trevor, has history
trevor  paired with Rashmi
ryan    solo
rupsi   has Prasad on this phone
price   solo, has a published date
admin   moderator, unpaired
new     a fresh account, starts at onboarding
apple   no test sign-in: real Sign in with Apple"

who="${1:-}"
if [ -z "$who" ]; then printf 'Usage: %s <user>\n\n%s\n' "$0" "$users"; exit 1; fi

SIM_NAME="${SIM_NAME:-iPhone 17 Pro}"
sim=$(xcrun simctl list devices available | grep -F "$SIM_NAME (" | head -1 | grep -oE '[0-9A-F-]{36}' || true)
[ -n "$sim" ] || { echo "No simulator called '$SIM_NAME'." >&2; exit 1; }
xcrun simctl bootstatus "$sim" -b >/dev/null
open -a Simulator

# Docker is OrbStack, and /var/run/docker.sock isn't linked.
if [ -d "$HOME/.orbstack" ]; then
  export PATH="$HOME/.orbstack/bin:$PATH" DOCKER_HOST="unix://$HOME/.orbstack/run/docker.sock"
fi

# The test users live in the local database: start it if it isn't up.
if ! curl -s -o /dev/null --max-time 2 http://127.0.0.1:54321; then
  echo "Starting local Supabase..."
  if [ -d "$HOME/.orbstack" ]; then
    open -a OrbStack
    for _ in $(seq 1 60); do docker info >/dev/null 2>&1 && break; sleep 1; done
  fi
  (cd "$(dirname "$0")/../.." && supabase start >/dev/null)
fi

# Put your names on the demo people (again after every `supabase db reset`, which restores the seed's).
docker exec -i supabase_db_lovelog psql -U postgres -d postgres -q -v ON_ERROR_STOP=1 < "$(dirname "$0")/names.sql"

args=()
[ "$who" = apple ] || args=(-uiTestUser "$who")
xcrun simctl launch --terminate-running-process "$sim" webdevtrev.Lovelog ${args[@]+"${args[@]}"} >/dev/null \
  || { echo "Couldn't launch. Build and run the app on $SIM_NAME from Xcode first." >&2; exit 1; }
echo "Launched as $who."

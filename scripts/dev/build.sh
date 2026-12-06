#!/usr/bin/env bash
# Build Love Log (LoveLog-Dev), install it on the simulator and, if you name a user, launch as them.
#   scripts/dev/build.sh            build + install only
#   scripts/dev/build.sh rashmi     build + install + start local Supabase + launch as Rashmi (see as.sh for names)
# Env: SIM_NAME (default "iPhone 17 Pro"), NO_GEN=1 to skip `xcodegen generate`.
set -euo pipefail
cd "$(dirname "$0")/../.."

SIM_NAME="${SIM_NAME:-iPhone 17 Pro}"
SCHEME=LoveLog-Dev
PROJECT=ios/LoveLog.xcodeproj

[ -f ios/Config/Dev.xcconfig ] || {
  echo "ios/Config/Dev.xcconfig is missing (it is gitignored). Copy ios/Config/Example.xcconfig to it and fill it in." >&2; exit 1; }

sim=$(xcrun simctl list devices available | grep -F "$SIM_NAME (" | head -1 | grep -oE '[0-9A-F-]{36}' || true)
[ -n "$sim" ] || { echo "No simulator called '$SIM_NAME'. Try: xcrun simctl list devices available" >&2; exit 1; }

if [ -z "${NO_GEN:-}" ]; then
  command -v xcodegen >/dev/null || { echo "xcodegen not found: brew install xcodegen" >&2; exit 1; }
  echo "Generating the Xcode project..."
  (cd ios && xcodegen generate >/dev/null)
fi

xcrun simctl bootstatus "$sim" -b >/dev/null
open -a Simulator

echo "Building $SCHEME for $SIM_NAME..."
log=$(mktemp)
if ! xcodebuild build -project "$PROJECT" -scheme "$SCHEME" -destination "id=$sim" >"$log" 2>&1; then
  grep -E "error:" "$log" | head -20 >&2
  echo "Build failed. Full log: $log" >&2
  exit 1
fi

products=$(xcodebuild -project "$PROJECT" -scheme "$SCHEME" -destination "id=$sim" -showBuildSettings 2>/dev/null \
  | awk -F' = ' '/^ *TARGET_BUILD_DIR/{print $2; exit}')
app="$products/LoveLog.app"
[ -d "$app" ] || { echo "Built, but no app at $app" >&2; exit 1; }

xcrun simctl install "$sim" "$app"
echo "Installed on $SIM_NAME."

if [ -n "${1:-}" ]; then
  exec "$(dirname "$0")/as.sh" "$1"
fi
echo "Run scripts/dev/as.sh <user> to launch as a test user."

#!/usr/bin/env bash
# What this checkout would build as: marketing version, build number, commit, and whether the tree is clean.
#   scripts/dev/version.sh            human-readable
#   scripts/dev/version.sh --env      KEY=value lines (the Xcode build phase reads these)
# Build number: CI_BUILD_NUMBER when Xcode Cloud sets it, otherwise the number of commits on HEAD.
# It only goes up along main, which is what TestFlight needs; upload TestFlight builds from main.
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root"

marketing=$(awk -F'"' '/MARKETING_VERSION:/ {print $2; exit}' ios/project.yml)
sha=$(git rev-parse --short=7 HEAD 2>/dev/null || echo unknown)
if [ -n "${CI_BUILD_NUMBER:-}" ]; then
  build="$CI_BUILD_NUMBER"; source="Xcode Cloud"
else
  build=$(git rev-list --count HEAD 2>/dev/null || echo 0); source="commit count"
  [ "$(git rev-parse --is-shallow-repository 2>/dev/null)" = true ] && source="commit count (SHALLOW CLONE: number is too low)"
fi
dirty=NO; [ -z "$(git status --porcelain --untracked-files=no 2>/dev/null)" ] || dirty=YES
branch=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo unknown)
tag=$(git describe --tags --abbrev=0 2>/dev/null || echo none)

if [ "${1:-}" = "--env" ]; then
  printf 'MARKETING_VERSION=%s\nBUILD_NUMBER=%s\nGIT_SHA=%s\nGIT_DIRTY=%s\n' "$marketing" "$build" "$sha" "$dirty"
else
  printf 'Version  %s (build %s, %s)\nCommit   %s on %s%s\nLast tag %s\n' \
    "$marketing" "$build" "$source" "$sha" "$branch" "$([ "$dirty" = YES ] && echo ' (uncommitted changes)')" "$tag"
fi

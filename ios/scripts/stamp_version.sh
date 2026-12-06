#!/usr/bin/env bash
# Xcode build phase: write the build number, commit and dirty flag into the built app's Info.plist.
# Nothing is committed per build; the number comes from scripts/dev/version.sh.
set -euo pipefail
plist="${TARGET_BUILD_DIR}/${INFOPLIST_PATH}"
eval "$("${SRCROOT}/../scripts/dev/version.sh" --env)"
set_key() { /usr/libexec/PlistBuddy -c "Set :$1 $2" "$plist" 2>/dev/null || /usr/libexec/PlistBuddy -c "Add :$1 string $2" "$plist"; }
set_key CFBundleVersion "$BUILD_NUMBER"
set_key LoveLogGitCommit "$GIT_SHA"
set_key LoveLogGitDirty "$GIT_DIRTY"
echo "Stamped build $BUILD_NUMBER ($GIT_SHA, dirty: $GIT_DIRTY)"

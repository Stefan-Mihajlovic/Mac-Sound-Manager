#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
configuration="${1:-Release}"
case "$configuration" in
  Debug|Release) ;;
  *) printf 'Usage: %s [Release|Debug]\n' "$0" >&2; exit 1 ;;
esac
if command -v xcodegen >/dev/null; then xcodegen generate; fi
xcodebuild -project "Mac Sound Manager.xcodeproj" -scheme "Mac Sound Manager" \
  -configuration "$configuration" -derivedDataPath build CODE_SIGN_IDENTITY=- build
# Refresh the bundle directory timestamp so Spotlight notices in-place builds.
touch "build/Build/Products/$configuration/Mac Sound Manager.app"
printf '\nApp: %s/build/Build/Products/%s/Mac Sound Manager.app\n' "$PWD" "$configuration"

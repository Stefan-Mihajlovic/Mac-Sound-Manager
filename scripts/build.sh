#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if command -v xcodegen >/dev/null; then xcodegen generate; fi
xcodebuild -project "Mac Sound Manager.xcodeproj" -scheme "Mac Sound Manager" \
  -configuration Debug -derivedDataPath build CODE_SIGN_IDENTITY=- build
# Refresh the bundle directory timestamp so Spotlight notices in-place builds.
touch "build/Build/Products/Debug/Mac Sound Manager.app"
printf '\nApp: %s/build/Build/Products/Debug/Mac Sound Manager.app\n' "$PWD"

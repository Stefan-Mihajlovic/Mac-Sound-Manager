#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

xcodebuild -project "Mac Sound Manager.xcodeproj" -scheme "Mac Sound Manager" \
  -configuration Release -derivedDataPath build 'ARCHS=arm64 x86_64' \
  ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY=- build

app="build/Build/Products/Release/Mac Sound Manager.app"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
staging=$(mktemp -d "${TMPDIR:-/tmp}/sound-manager-dmg.XXXXXX")
trap 'rm -rf "$staging"' EXIT
mkdir -p dist
ditto "$app" "$staging/Mac Sound Manager.app"
ln -s /Applications "$staging/Applications"
codesign --verify --deep --strict "$staging/Mac Sound Manager.app"
hdiutil create -volname "Mac Sound Manager" -srcfolder "$staging" \
  -format UDZO -ov "dist/Mac-Sound-Manager-${version}-universal.dmg"
hdiutil verify "dist/Mac-Sound-Manager-${version}-universal.dmg"

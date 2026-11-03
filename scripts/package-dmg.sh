#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

if command -v xcodegen >/dev/null; then xcodegen generate; fi

xcodebuild -project "Mac Sound Manager.xcodeproj" -scheme "Mac Sound Manager" \
  -configuration Release -derivedDataPath build 'ARCHS=arm64 x86_64' \
  ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY=- build

app="build/Build/Products/Release/Mac Sound Manager.app"
for architecture in arm64 x86_64; do
  lipo "$app/Contents/MacOS/Mac Sound Manager" -verify_arch "$architecture"
done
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

# Publish only the checksum for the package produced by this invocation.
(cd dist && shasum -a 256 "Mac-Sound-Manager-${version}-universal.dmg" > SHA256SUMS.txt)
printf '\nDevelopment package: %s/dist/Mac-Sound-Manager-%s-universal.dmg\n' "$PWD" "$version"

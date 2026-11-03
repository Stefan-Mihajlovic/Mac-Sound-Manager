#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
preview="build/marketing/Mac Sound Manager Preview.app"
mkdir -p "$preview/Contents/MacOS"
xcrun clang -std=c11 -O2 -mmacosx-version-min=14.2 -c Sources/Audio/NativeDSP.c -o build/marketing/NativeDSP.o
xcrun swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.2" \
  -import-objc-header Sources/Audio/NativeDSP.h \
  Sources/SoundModel.swift Sources/Audio/*.swift Sources/MixerStore.swift \
  Sources/AppAppearance.swift Sources/Views/*.swift tools/marketing/MarketingPreview.swift \
  build/marketing/NativeDSP.o -o "$preview/Contents/MacOS/MarketingPreview"
cat > "$preview/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.stefanmihajlovic.msm.marketing</string>
<key>CFBundleName</key><string>Mac Sound Manager Preview</string>
<key>CFBundleExecutable</key><string>MarketingPreview</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSHighResolutionCapable</key><true/>
<key>LSMinimumSystemVersion</key><string>14.2</string>
</dict></plist>
PLIST
codesign --force --sign - "$preview"
printf 'Preview: %s/%s\n' "$PWD" "$preview"

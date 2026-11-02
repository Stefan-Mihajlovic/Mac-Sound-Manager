#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
composer="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
"$composer" Resources/SoundManager.icon --export-image --output-file Design/Icon-preview.png --platform macOS --rendition Default --width 1024 --height 1024 --scale 1
mkdir -p build/DockIcon.iconset
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" Design/Icon-preview.png --out "build/DockIcon.iconset/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z "$double" "$double" Design/Icon-preview.png --out "build/DockIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns build/DockIcon.iconset -o Resources/DockIcon.icns

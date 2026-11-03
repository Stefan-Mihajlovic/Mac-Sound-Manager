#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/tests
clang -std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined \
  Tests/NativeDSPTests.c Sources/Audio/NativeDSP.c -o build/tests/dsp-tests
build/tests/dsp-tests
clang -std=c11 -O1 -mmacosx-version-min=14.2 -c Sources/Audio/NativeDSP.c -o build/tests/NativeDSP.o
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.2" -import-objc-header Sources/Audio/NativeDSP.h \
  Sources/SoundModel.swift Sources/Audio/AudioDevices.swift Sources/Audio/AudioHardware.swift Sources/Audio/ProcessAudioRoute.swift \
  Sources/MixerStore.swift Tests/MixerLifecycleTests.swift build/tests/NativeDSP.o \
  -o build/tests/mixer-lifecycle-tests
build/tests/mixer-lifecycle-tests
swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.2" \
  Sources/AppAppearance.swift Tests/AppAppearanceTests.swift -o build/tests/appearance-tests
build/tests/appearance-tests

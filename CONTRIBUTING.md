# Contributing

Thanks for helping improve Mac Sound Manager. Small, focused pull requests are welcome.
For a larger change, open an issue first so we can agree on the behavior and scope.

## Local setup

1. Clone this repository and open `Mac Sound Manager.xcodeproj` in Xcode 27 or newer.
2. Build with `bash scripts/build.sh`.
3. Run `bash scripts/test.sh` before submitting a change.
4. For a universal release build and DMG, run `bash scripts/package-dmg.sh`.

The checked-in project needs no package downloads. `project.yml` is the XcodeGen source;
if changing targets or resources, regenerate the project with `xcodegen generate` and
include both files. Keep machine-specific Xcode settings and build products out of Git.

## Changes and testing

- Keep the app native: SwiftUI/AppKit for UI and Core Audio for routing.
- Keep work on the audio callback bounded; avoid allocation, locks and UI work there.
- Preserve the original audio path if capture cannot start. Test bypass and shutdown.
- Use isolated preferences and fake routes for lifecycle tests. Do not make tests alter
  the developer's app volumes or ask for audio-capture permission.
- For UI changes, check both appearances, window resizing and keyboard accessibility.
- For routing changes, report the macOS version, CPU architecture, output device and
  manual playback checks. Passing unit tests is not proof of hardware compatibility.
- Do not add telemetry, uploads or recordings without an explicit project discussion.

Include the problem, the resulting behavior, and checks performed in your pull request.
Never include private audio, access tokens, identifying logs or unrelated app data.
Treat contributors respectfully and keep feedback focused on the work.

By submitting a contribution, you agree that it is provided under the project's MIT license.

<p align="center"><img src="Design/Icon-preview-small.png" width="112" alt="Mac Sound Manager icon"></p>

# Mac Sound Manager

A native, open-source volume mixer for your Mac. Set each app's volume, shape its EQ,
choose its output device, and keep the controls in your menu bar.

[Download development builds](https://github.com/Stefan-Mihajlovic/Mac-Sound-Manager/releases) · [Report a bug](https://github.com/Stefan-Mihajlovic/Mac-Sound-Manager/issues) · [Contribute](CONTRIBUTING.md)

**macOS 14.2+ · Apple Silicon and Intel · MIT licensed**

![Mac Sound Manager with music and browser apps](Design/Screenshots/mixer.webp)

*Real app views with staged music/browser apps and example audio devices.*

## Install

Download the universal DMG from Releases, open it, and drag **Mac Sound Manager** into
**Applications**. Launch it from Applications and use the menu-bar icon to reopen the mixer.
Dock visibility is off by default. macOS may ask for System Audio Recording permission
when you enable processing for an app.

This is **early development software**, ad-hoc signed but not Developer ID signed or notarized by Apple.
macOS may block a downloaded build; if you trust the source, use the app-specific
Open Anyway option in System Settings → Privacy & Security. Do not disable Gatekeeper.
You can also build from source using the instructions below.


Native macOS mixer built with SwiftUI, AppKit, Core Audio, and a macOS-only DSP module. Independent of the Windows project and browser extension.

## Features

- All open foreground apps appear, including apps with no audio session or playback.
- Browser helpers are grouped under their parent application; icons come from macOS.
- Set volume, mute, balance, and EQ before playback. Editing a control arms the app automatically.
- Set each app’s background volume as a percentage of its normal volume. For example, Music at 80% with background volume at 25% plays at 20% when you switch away and returns to 80% when you come back. Background volume defaults to 100%.
- Read the left and right percentages beside the balance slider or reset to 50% on each side.
- Settings and armed state persist by bundle ID. Audio processes that appear later receive those settings, including after app relaunch.
- Menu-bar popup with app icons, vertical volume sliders, percentages, and mute buttons.
- Stacked horizontal volume rows, with a darker full-height inspector for the selected app’s ten-band EQ and L/R balance.
- Save edited EQ curves as named presets; custom presets appear below a separator in the Presets menu, persist across launches and can be applied to any app. Presets contain EQ bands only.
- Delete saved presets from Presets → Delete preset, with confirmation. Deletion persists and leaves any already-applied app EQ unchanged.
- Compact native title-bar power/settings controls, an output-device footer, and on-demand search (⌘F; Esc closes). Search does not receive launch focus.
- Master power in the main window and menu-bar popup; bypass retains all settings and restores them on power-on.
- Native Settings with Show in menu bar (on by default), Show in Dock (off by default), and Launch at login (off by default).
- Native layered Icon Composer app icon, including the compiled legacy macOS icon.
- Independent app routes, volume up to 200%, gain smoothing, and sample-peak protection.
- Choose a separate output device for each app, or let it follow the system output. Device selections persist across launches.
- System-device controls for output, microphone input, and sound-effects destination, with hardware output/input volume where supported.

## Build

Create a universal Intel/Apple Silicon DMG with `bash scripts/package-dmg.sh`. The development package appears in `dist/` and is locally signed, not notarized.

Requires **Xcode 27 or newer** for the Icon Composer asset. Deployment target is macOS 14.2. The Xcode project is checked in; XcodeGen is optional unless regenerating it.

```sh
bash scripts/build.sh
open "build/Build/Products/Release/Mac Sound Manager.app"
```

The build script defaults to optimized Release builds for everyday use. Use `bash scripts/build.sh Debug` when debugging; that app is in `build/Build/Products/Debug/`.

Icon Composer source: `Resources/SoundManager.icon`. The mixer symbol uses eight editable SVG layers across four groups. Icon Composer supplies the glass, blur, refraction, lighting and shadows; there are no bitmap layers. Design details are in `Design/IconDesign.md`. The compiler produces `Assets.car` and `SoundManager.icns`. `scripts/export-icon.sh` also packages an Icon Composer render into `DockIcon.icns`, explicitly assigned at runtime with transparent margins to avoid generic or oversized Dock artwork in development builds.

## Controls and capture

Dragging a slider or changing an effect saves and arms the app. If no audio process exists, the setting waits without creating a capture route. Core Audio process notifications attach the route when the app creates an audio process. An existing idle process can be tapped while waiting for sound. The original source remains audible during permission/signal preflight; processing starts after the first non-silent sample is received. **This does not guarantee that the first samples of newly started audio are attenuated.** Capture permission and hardware latency still need end-to-end validation.

macOS may request System Audio Recording permission. No audio is written to disk or transmitted. A gray dot means an app is armed; a blue dot means its processing route is active. Pending capture remains armed while silent instead of timing out. If permission is denied, the original audio is not suppressed; grant permission in System Settings and retry with the channel’s Disable processing / Enable processing command.

Closing the window keeps the menu-bar mixer running. Bypass disables a route while retaining its volume/EQ values. Master power bypasses all routes without disarming apps or clearing preferences. Control edits made while off are saved for the next power-on. Power state also persists across launches. Quit stops all capture but retains the armed preferences for the next launch. Sleep, output changes, and process replacement tear down obsolete routes and reconnect armed apps when available.

Master power off also stops periodic audio discovery and its Core Audio process listener. App launch/exit notifications and manual refresh remain available; turning power on immediately refreshes the audio inventory before reconnecting saved routes.

### Audio routing

Select an app in the main mixer, then use **Output** in its detail panel to select a destination. **System output** follows the Mac's default output; choosing a named device pins that app to its stable device UID. Volume, balance, and EQ are applied before playback on the selected output. Each app can use one destination at a time.

If a selected device disconnects, its processing route stops and the app's original audio is restored. The saved selection remains visible as disconnected and reconnects automatically when that device returns. Bypass and master Off restore original audio rather than maintaining redirection; selections edited while Off take effect on power-on.

Use **Open system devices** in the menu-bar popup, or expand **System devices** in the main mixer, to change macOS's default output, input, or sound-effects destination. These are system settings and remain usable while app processing is Off. Output/input volume controls appear only when the device exposes a writable master volume; other devices use their own hardware controls. Hardware changes are observed through Core Audio notifications, without another polling timer.

## Startup

Settings → Launch at login uses [Apple’s SMAppService](https://developer.apple.com/documentation/servicemanagement/smappservice/mainapp). It is off until explicitly enabled. macOS may require approval in Login Items; Settings shows that status and a link. Keep the app at a stable location before enabling startup. Saved app volumes, mute, balance, EQ and power state restore on launch.

The app runs without a Dock icon by default. Closing the mixer window keeps audio processing running; use the menu-bar popup’s Open mixer action to return. Settings → Show in Dock and Show in menu bar apply immediately and persist independently. If both are hidden, open the app from Applications or Spotlight to reopen the mixer. Quit in the popup’s actions menu exits the app.

## Validation

```sh
bash scripts/test.sh
```

DSP tests run with AddressSanitizer and UndefinedBehaviorSanitizer. Lifecycle tests use isolated preferences and fake audio routes, checking idle app visibility, prepared settings, the first route's parameters, live updates, process replacement, close/reopen persistence, bypass, power-off/restart/restore, edits while off, and helper ownership. They do not request recording permission or change real app volumes.

Routing lifecycle tests cover independent destinations, disconnect/reconnect with a changed device ID, sample-rate changes, saved selections, system-default following, and cancellation of stale queued starts. A silent hardware probe verified output-device binding and 44.1/48 kHz source-format conversion on the built-in speakers. Simultaneous playback on two physical devices and long-running mixed-device clock drift still need hardware validation.

The native main window and menu-bar popup were visually inspected; idle app discovery, app icons, and helper grouping were verified on the development Mac. Live audio capture, permission denial/recovery, Bluetooth, long-running drift, and sleep/output switching still require hardware validation.

## Scope

Controls are per application, not per window or browser tab. Apps can share one process/audio stream across several windows. Protected media and unusual outputs are unverified. The engine currently accepts stereo Float32; each route has its own sample-peak limiter, not a global summed-output or true-peak limiter. The capture/playback ring buffer bounds backlog; adaptive clock correction remains future work.

Presets are EQ curves, not speech isolation or dynamic-range compression. System-wide/master effects, richer compression, Audio Unit plug-ins, multi-output/AirPlay groups, extension integration and Developer ID signing/notarization remain future milestones. This is not full SoundSource feature parity.

## Website screenshots

`tools/marketing/build-preview.sh` builds a separate preview app using the shipping
SwiftUI views, staged browser/music app data, and isolated preferences. It never
starts audio capture. Demo data is not included in the distributed application.
See [the capture guide](tools/marketing/README.md) for reproducible website images.

## Contributing and license

See [CONTRIBUTING.md](CONTRIBUTING.md) for setup and contribution guidelines,
[SECURITY.md](SECURITY.md) for private vulnerability reports, and [CHANGELOG.md](CHANGELOG.md)
for release history. Source code and the project's original icon artwork are released
under the [MIT License](LICENSE). Apple frameworks and system symbols remain subject to
Apple's terms; third-party app icons displayed at runtime belong to their respective owners.

Copyright © 2026 Stefan Mihajlovic.

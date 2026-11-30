# Changelog

## 0.4.1 — 2026-11-30

- Set a background volume for each app. It plays at that percentage of its normal volume while another app is in front and returns to its normal volume when you switch back. The default is 100%.
- Read the left and right balance percentages at the ends of the slider. Use the reset button to return to 50% on each side.
- System device menus now align with the right edge of the panel, and the input and output volume sliders start at the left margin.

The universal development DMG supports Apple Silicon and Intel Macs running macOS 14.2 or later. It is ad-hoc signed and distributed without Apple notarization.

## 0.4.0 — 2026-11-03

Development release: output routing, system devices and a refined mixer.

- Route each app to a connected output device or follow the system output; saved choices survive relaunches and device reconnection.
- Change the system output, microphone input and sound-effects destination. Adjust hardware output/input volume where the device supports it.
- Choose app outputs directly in the detail panel, with separate Output, Equalizer and Balance sections.
- Keep System devices collapsed at launch, with a smooth reveal that leaves controls at their natural size.
- Open System devices directly from the compact menu-bar mixer, alongside Open mixer.
- Remove redundant processing-off messages and simplify device menus.
- Reduce redundant app-list updates, stop audio polling while powered off or asleep, and skip flat EQ work after filter tails drain.
- Default local builds to optimized Release; expand routing and DSP regression checks.

The universal DMG is ad-hoc signed, not Developer ID signed or notarized by Apple.
This remains a development prerelease. Bluetooth, simultaneous playback on multiple
physical devices, long-running clock drift and capture recovery still need broader
hardware testing. See the README for capture behavior and supported formats.

## 0.3.2 — 2026-11-02

First public development release.

- Per-app volume, mute, ten-band EQ and stereo balance.
- Open apps appear before playback; saved settings attach when an audio process is available.
- Named EQ presets with save, reuse and deletion.
- Compact menu-bar mixer and a full mixer window.
- Persistent master bypass, app settings and optional launch at login.
- Independent menu-bar and Dock visibility. Dock visibility defaults to off.
- Editable vector Icon Composer icon and universal Intel/Apple Silicon DMG.

This is an early build. See the README for capture preflight, supported audio formats
and the hardware scenarios that still need validation.

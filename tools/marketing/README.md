# Website screenshot fixture

Run `DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer bash tools/marketing/build-preview.sh`
(or omit DEVELOPER_DIR if the selected Xcode is current).

Open `build/marketing/Mac Sound Manager Preview.app`. This is a separate executable
built from the shipping SwiftUI views. It uses Music, Safari, Microsoft Edge,
Podcasts and QuickTime Player with example volumes, EQ and device destinations.
The preview uses isolated UserDefaults and no audio capture or device observers.
Do not operate the system-device controls: those are real shared controls.
The fictitious device IDs are presentation data, not real hardware identifiers.

Capture the main window, expand System devices for its detail image, and open the
Output or Presets menus as needed. Command-Shift-M opens the quick mixer preview;
Settings opens the shared settings view. Do not toggle launch at login in the fixture.

Website delivery uses WebP, retaining native dark UI, window corners and the
existing site's silver-blue screenshot surrounds. The distributed app includes
neither this entry point nor its fixture data. Screenshots depict example app/device
configurations; they are not evidence of hardware routing validation.

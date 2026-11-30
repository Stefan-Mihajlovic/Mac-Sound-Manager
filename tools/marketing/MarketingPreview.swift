import SwiftUI

// This executable is built separately from the shipping app. It uses the real
// views, isolated preferences and fixture devices, with no live audio capture.
@main
struct MarketingPreview: App {
    @State private var mixer = MarketingData.makeMixer()
    @State private var expanded = false
    private let appearance = AppAppearance(
        defaults: UserDefaults(suiteName: "com.stefanmihajlovic.msm.marketing.appearance")!,
        applyDockVisibility: { _ in })

    var body: some Scene {
        Window("Mac Sound Manager", id: "mixer") {
            MixerView(mixer: mixer, systemDevicesExpanded: $expanded)
                .tint(.blue).preferredColorScheme(.dark)
                .environment(\.controlActiveState, .active)
                .onAppear { NSApp.activate(ignoringOtherApps: true) }
                .frame(minWidth: 880, minHeight: 620)
        }
        .defaultSize(width: 1020, height: 690)
        .windowToolbarStyle(.unifiedCompact)
        .commands {
            CommandGroup(after: .windowArrangement) {
                PreviewWindowButtons()
            }
        }
        Window("Quick mixer", id: "quick") {
            QuickMixer(mixer: mixer, systemDevicesExpanded: $expanded)
                .tint(.blue).preferredColorScheme(.dark)
                .environment(\.controlActiveState, .active)
                .onAppear { NSApp.activate(ignoringOtherApps: true) }
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        Settings {
            SettingsView(appearance: appearance)
                .tint(.blue).preferredColorScheme(.dark)
                .environment(\.controlActiveState, .active)
                .onAppear { NSApp.activate(ignoringOtherApps: true) }
        }
    }
}

private struct PreviewWindowButtons: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("Show quick mixer preview") { openWindow(id: "quick") }
            .keyboardShortcut("m", modifiers: [.command, .shift])
    }
}

@MainActor private enum MarketingData {
    static func makeMixer() -> MixerStore {
        let defaults = UserDefaults(suiteName: "com.stefanmihajlovic.msm.marketing.fixtures")!
        defaults.removePersistentDomain(forName: "com.stefanmihajlovic.msm.marketing.fixtures")
        defaults.set(true, forKey: "mixerPower.v1")
        let apps: [(String, String, String)] = [
            ("com.apple.Music", "Music", "/System/Applications/Music.app"),
            ("com.apple.Safari", "Safari", "/Applications/Safari.app"),
            ("com.microsoft.edgemac", "Microsoft Edge", "/Applications/Microsoft Edge.app"),
            ("com.apple.podcasts", "Podcasts", "/System/Applications/Podcasts.app"),
            ("com.apple.QuickTimePlayerX", "QuickTime Player", "/System/Applications/QuickTime Player.app")
        ]
        let inventory = apps.map { id, name, path in
            AudioApplication(id: id, name: name,
                icon: NSWorkspace.shared.icon(forFile: URL(fileURLWithPath: path).resolvingSymlinksInPath().path), processes: [])
        }
        let state = AudioDeviceState(devices: [
            AudioDevice(id: 1, uid: "preview-speakers", name: "MacBook Pro Speakers", outputVolume: 0.56),
            AudioDevice(id: 2, uid: "preview-headphones", name: "Studio Headphones", outputVolume: 0.72),
            AudioDevice(id: 3, uid: "preview-mic", name: "MacBook Pro Microphone",
                hasOutput: false, hasInput: true, canDefaultOutput: false,
                canDefaultInput: true, canPlayAlerts: false, inputVolume: 0.42)
        ], output: 1, input: 3, alerts: 1)
        let mixer = MixerStore(preferences: defaults, monitorHardware: false,
            inventory: { inventory }, readDevices: { state })
        let volumes = [0.8, 0.55, 1.2, 0.65, 1.0]
        for (index, app) in inventory.enumerated() {
            mixer.settings[app.id] = AppSoundSettings(volume: volumes[index])
        }
        mixer.settings["com.apple.Music"] = AppSoundSettings(
            outputDeviceUID: "preview-headphones", outputDeviceName: "Studio Headphones",
            volume: 0.8, backgroundVolume: 0.25, balance: -0.2,
            bands: [3, 3, 2, 1, 0, 0, 1, 2, 2, 1])
        mixer.armedIDs = ["com.apple.Music", "com.microsoft.edgemac"]
        mixer.enabledIDs = mixer.armedIDs
        mixer.selectedID = "com.apple.Music"
        _ = try? mixer.savePreset(name: "Evening listening", bands: [3, 3, 2, 1, 0, 0, 1, 2, 2, 1])
        return mixer
    }
}

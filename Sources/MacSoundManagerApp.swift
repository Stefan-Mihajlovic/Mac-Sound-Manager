import SwiftUI

@main
struct MacSoundManagerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var mixer = MixerStore()
    @State private var systemDevicesExpanded = false
    var body: some Scene {
        Window("Mac Sound Manager", id: "mixer") {
            MixerRootView(mixer: mixer, appDelegate: appDelegate, systemDevicesExpanded: $systemDevicesExpanded)
                .tint(.blue).frame(minWidth: 880, minHeight: 520)
        }
        .defaultSize(width: 1020, height: 600)
        .windowToolbarStyle(.unifiedCompact)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Refresh applications") { mixer.refresh() }
                    .keyboardShortcut("r", modifiers: .command)
                Button(mixer.isPoweredOn ? "Turn mixer off" : "Turn mixer on") { mixer.setPower(!mixer.isPoweredOn) }
                    .keyboardShortcut("b", modifiers: [.command, .shift])
            }
        }
        Settings { SettingsView(appearance: appDelegate.appearance) }
        MenuBarExtra("Sound Manager", systemImage: "slider.vertical.3", isInserted: Binding(
            get: { appDelegate.appearance.showInMenuBar },
            set: { appDelegate.appearance.setMenuBarVisible($0) }
        )) {
            QuickMixer(mixer: mixer, systemDevicesExpanded: $systemDevicesExpanded)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MixerRootView: View {
    let mixer: MixerStore
    let appDelegate: AppDelegate
    @Binding var systemDevicesExpanded: Bool
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        MixerView(mixer: mixer, systemDevicesExpanded: $systemDevicesExpanded)
            .onAppear {
                // Keep a scene action available even when both app icons are hidden.
                // Reopening from Finder or Spotlight brings the mixer back.
                appDelegate.reopenMixer = {
                    openWindow(id: "mixer")
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let appearance = AppAppearance()
    var reopenMixer: (() -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        appearance.apply()
        // An explicit rendered fallback also handles a stale Launch Services icon cache
        // when running an unsigned development build from DerivedData.
        if let url = Bundle.main.url(forResource: "DockIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: url) {
            // Icon Composer's preview fills its canvas. Unlike the compiled icon,
            // this fallback needs its own transparent Dock margins.
            let canvas = NSSize(width: 1024, height: 1024)
            NSApp.applicationIconImage = NSImage(size: canvas, flipped: false) { bounds in
                icon.draw(in: bounds.insetBy(dx: bounds.width * 0.1, dy: bounds.height * 0.1),
                          from: .zero, operation: .sourceOver, fraction: 1)
                return true
            }
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        reopenMixer?()
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

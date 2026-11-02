import SwiftUI

@main
struct MacSoundManagerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var mixer = MixerStore()
    var body: some Scene {
        Window("Mac Sound Manager", id: "mixer") {
            MixerRootView(mixer: mixer, appDelegate: appDelegate)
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
            QuickMixer(mixer: mixer)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MixerRootView: View {
    let mixer: MixerStore
    let appDelegate: AppDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        MixerView(mixer: mixer)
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

struct QuickMixer: View {
    let mixer: MixerStore
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    private var width: CGFloat { min(650, max(320, CGFloat(mixer.applications.count) * 82 + 28)) }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Label(mixer.outputName, systemImage: "hifispeaker")
                    .font(.system(size: 12, weight: .medium)).lineLimit(1)
                Spacer()
                PowerButton(mixer: mixer)
                MixerActions(mixer: mixer)
            }.padding(.horizontal, 16).padding(.vertical, 12)
            Divider()
            if let notice = mixer.notice { MixerNotice(text: notice) { mixer.notice = nil } }
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(mixer.applications) { app in ChannelStrip(app: app, mixer: mixer) }
                }.padding(.horizontal, 12).padding(.vertical, 6)
            }.frame(height: 256)
            if mixer.applications.isEmpty { Text("No open apps").font(.caption).foregroundStyle(.secondary).padding(10) }
            Divider()
            HStack(spacing: 6) {
                Button {
                    openSettings()
                    NSApp.activate(ignoringOtherApps: true)
                } label: { MixerControlLabel(symbol: "gearshape") }
                    .modifier(MixerControlStyle()).help("Settings")
                Spacer()
                Button {
                    openWindow(id: "mixer")
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    MixerControlLabel(symbol: "slider.horizontal.3", title: "Open mixer")
                }.modifier(MixerControlStyle())
            }.padding(.horizontal, 16).padding(.vertical, 10)
        }.frame(width: width)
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

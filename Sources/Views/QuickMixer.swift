import SwiftUI

struct QuickMixer: View {
    let mixer: MixerStore
    @Binding var systemDevicesExpanded: Bool
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    private var width: CGFloat { min(650, max(380, CGFloat(mixer.applications.count) * 82 + 28)) }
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
                    systemDevicesExpanded = true
                    openWindow(id: "mixer")
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    MixerControlLabel(symbol: "speaker.wave.2", title: "Open system devices")
                }.modifier(MixerControlStyle())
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

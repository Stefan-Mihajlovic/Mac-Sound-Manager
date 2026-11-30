import SwiftUI

enum MixerLayout {
    static let headerHeight: CGFloat = 52
}

struct MixerView: View {
    @Bindable var mixer: MixerStore
    @Binding var systemDevicesExpanded: Bool
    @State private var showingSearch = false
    @FocusState private var searchFocused: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                SystemAudioControls(mixer: mixer, expanded: $systemDevicesExpanded)
                Divider().opacity(0.5)
                HStack(spacing: 10) {
                    if showingSearch {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Find an app", text: $mixer.search)
                            .textFieldStyle(.plain)
                            .focused($searchFocused)
                            .onExitCommand(perform: closeSearch)
                            .task { searchFocused = true }
                    } else {
                        Text("Applications").font(.system(size: 13, weight: .semibold))
                        Text("\(mixer.applications.count)")
                            .font(.system(size: 11).monospacedDigit()).foregroundStyle(.tertiary)
                        Spacer()
                    }
                    Button {
                        if showingSearch && searchFocused { closeSearch() }
                        else { showingSearch = true; searchFocused = true }
                    } label: {
                        Image(systemName: showingSearch ? "xmark" : "magnifyingglass")
                            .font(.system(size: 12)).frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .help(showingSearch ? "Close search (Esc)" : "Find an app (⌘F)")
                    .accessibilityLabel(showingSearch ? "Close search" : "Find an app")
                    .keyboardShortcut("f", modifiers: .command)
                }
                .frame(height: 28).padding(.horizontal, 22).padding(.vertical, 12)
                if let notice = mixer.notice { MixerNotice(text: notice) { mixer.notice = nil } }
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(mixer.visibleApps) { app in
                            ApplicationRow(app: app, mixer: mixer)
                        }
                        if mixer.visibleApps.isEmpty {
                            Text(mixer.search.isEmpty ? "No open apps" : "No matches")
                                .foregroundStyle(.secondary).padding(24)
                        }
                    }.padding(.horizontal, 12).padding(.bottom, 12)
                }
                HStack(spacing: 8) {
                    Image(systemName: "hifispeaker").font(.system(size: 11))
                    Text(mixer.outputName).lineLimit(1)
                    Spacer(minLength: 8)
                }
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .padding(.horizontal, 22).padding(.vertical, 13)
                .overlay(alignment: .top) { Divider().opacity(0.5) }
            }.frame(minWidth: 350, idealWidth: 480, maxWidth: .infinity, maxHeight: .infinity)

            Group {
                if let app = mixer.selectedApp {
                    AppDetailView(app: app, mixer: mixer)
                } else {
                    Text("Select an app").foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minWidth: 450, idealWidth: 490, maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(colorScheme == .dark ? Color(white: 0.075) : Color(white: 0.94))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .toolbar {
            if #available(macOS 26.0, *) {
                ToolbarItem(placement: .primaryAction) { toolbarControls }
                    .sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .primaryAction) { toolbarControls }
            }
        }
    }

    private var toolbarControls: some View {
        HStack(spacing: 6) {
            PowerButton(mixer: mixer)
            SettingsLink { MixerControlLabel(symbol: "gearshape") }
                .modifier(MixerControlStyle()).help("Settings")
        }
        .padding(.trailing, 6)
    }

    private func closeSearch() {
        searchFocused = false
        showingSearch = false
        mixer.search = ""
    }
}

struct ApplicationRow: View {
    let app: AudioApplication
    let mixer: MixerStore
    private var sound: AppSoundSettings { mixer.sound(app.id) }
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                AppIcon(icon: app.icon, size: 28)
                Text(app.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(Int(sound.volume * 100))%")
                    .font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Button {
                    mixer.selectedID = app.id
                    mixer.update(app.id) { $0.muted.toggle() }
                } label: {
                    Image(systemName: sound.muted ? "speaker.slash.fill" : "speaker.wave.2")
                        .frame(width: 28)
                }.buttonStyle(.borderless)
                    .accessibilityLabel("\(sound.muted ? "Unmute" : "Mute") \(app.name)")
                Slider(value: Binding(get: { mixer.sound(app.id).volume }, set: { value in
                    mixer.selectedID = app.id
                    mixer.update(app.id) { $0.volume = value }
                }), in: 0...2).accessibilityLabel("\(app.name) volume")
            }
            if mixer.isPoweredOn && mixer.armedIDs.contains(app.id) {
                HStack {
                    Spacer()
                    Text(mixer.status(app.id)).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
        .background(mixer.selectedID == app.id ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.025),
                    in: RoundedRectangle(cornerRadius: 9))
        .contentShape(Rectangle())
        .onTapGesture { mixer.selectedID = app.id }
        .accessibilityAction(named: "Show equalizer") { mixer.selectedID = app.id }
    }
}

struct MixerControlLabel: View {
    let symbol: String
    var title: String? = nil
    @State private var hovering = false
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).frame(width: 14, height: 14)
            if let title { Text(title).frame(minWidth: 22) }
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, title == nil ? 0 : 8)
        .frame(minWidth: 24, minHeight: 24, maxHeight: 24)
        .background(Color.primary.opacity(hovering ? 0.11 : 0.055), in: Capsule())
        .overlay { Capsule().strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.5) }
        .contentShape(Capsule())
        .onHover { hovering = $0 }
    }
}

struct MixerControlStyle: ViewModifier {
    func body(content: Content) -> some View {
        content.buttonStyle(.plain)
    }
}

struct PowerButton: View {
    let mixer: MixerStore
    var body: some View {
        Button { mixer.setPower(!mixer.isPoweredOn) } label: {
            MixerControlLabel(symbol: "power", title: mixer.isPoweredOn ? "On" : "Off")
                .foregroundStyle(mixer.isPoweredOn ? Color.accentColor : Color.secondary)
        }.modifier(MixerControlStyle())
            .accessibilityLabel(mixer.isPoweredOn ? "Turn mixer off" : "Turn mixer on")
            .accessibilityValue(mixer.isPoweredOn ? "On" : "Off")
            .help(mixer.isPoweredOn ? "Turn mixer off" : "Restore saved mix")
    }
}

struct AppIcon: View {
    let icon: NSImage?
    let size: CGFloat
    var body: some View {
        Group {
            if let icon { Image(nsImage: icon).resizable().scaledToFit() }
            else { Image(systemName: "waveform.circle.fill").resizable().scaledToFit().foregroundStyle(.secondary) }
        }.frame(width: size, height: size)
    }
}

struct ChannelStrip: View {
    let app: AudioApplication
    let mixer: MixerStore
    var compact = true
    private var sound: AppSoundSettings { mixer.sound(app.id) }

    var body: some View {
        VStack(spacing: 9) {
            Button { mixer.selectedID = app.id } label: {
                VStack(spacing: 7) {
                    AppIcon(icon: app.icon, size: compact ? 32 : 38)
                        .overlay(alignment: .bottomTrailing) {
                            if mixer.armedIDs.contains(app.id) {
                                Circle().fill(mixer.enabledIDs.contains(app.id) ? Color.accentColor : Color.secondary)
                                    .frame(width: 7, height: 7).overlay(Circle().stroke(.background, lineWidth: 1.5))
                            }
                        }
                    Text(app.name).font(.system(size: compact ? 11 : 12)).lineLimit(1)
                        .truncationMode(.tail).frame(width: compact ? 68 : 88)
                }
                .contentShape(Rectangle())
            }.buttonStyle(.plain).help(app.name)
            Text("\(Int(sound.volume * 100))%")
                .font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(.secondary)
            NativeVerticalSlider(value: Binding(get: { mixer.sound(app.id).volume }, set: { value in
                mixer.update(app.id) { $0.volume = value }
            }), range: 0...2, label: "\(app.name) volume", percentage: true)
                .frame(width: 30, height: compact ? 118 : 130)
            Button { mixer.update(app.id) { $0.muted.toggle() } } label: {
                MixerControlLabel(symbol: sound.muted ? "speaker.slash.fill" : "speaker.wave.2")
                    .foregroundStyle(sound.muted ? Color.accentColor : Color.secondary)
            }
            .modifier(MixerControlStyle()).help(sound.muted ? "Unmute \(app.name)" : "Mute \(app.name)")
            .accessibilityLabel(sound.muted ? "Unmute \(app.name)" : "Mute \(app.name)")
        }
        .padding(.vertical, 10).frame(width: compact ? 76 : 96)
        .background(!compact && mixer.selectedID == app.id ? Color.primary.opacity(0.055) : .clear,
                    in: RoundedRectangle(cornerRadius: 10))
        .contextMenu {
            Button("Reset volume") { mixer.update(app.id) { $0.volume = 1; $0.muted = false } }
            Button(mixer.armedIDs.contains(app.id) ? "Disable processing" : "Enable processing") {
                if mixer.armedIDs.contains(app.id) { mixer.disable(app.id) } else { mixer.enable(app) }
            }
        }
    }
}

struct MixerActions: View {
    let mixer: MixerStore
    var body: some View {
        Menu {
            Button("Refresh") { mixer.refresh() }
            Button(mixer.isPoweredOn ? "Turn mixer off" : "Turn mixer on") { mixer.setPower(!mixer.isPoweredOn) }
            Divider()
            Button("Quit") { NSApp.terminate(nil) }
        } label: {
            MixerControlLabel(symbol: "ellipsis")
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
        .modifier(MixerControlStyle()).fixedSize().help("Mixer actions")
    }
}

struct MixerNotice: View {
    let text: String
    let dismiss: () -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.circle")
            Text(text).font(.caption).frame(maxWidth: .infinity, alignment: .leading)
            Button(action: dismiss) { Image(systemName: "xmark") }.buttonStyle(.plain).help("Dismiss")
        }.padding(12).background(Color.orange.opacity(0.1))
    }
}


struct AppOutputMenu: View {
    let app: AudioApplication
    let mixer: MixerStore
    var body: some View {
        Menu {
            Picker("Output for \(app.name)", selection: Binding(
                get: { mixer.sound(app.id).outputDeviceUID ?? "" },
                set: { mixer.selectOutput($0.isEmpty ? nil : $0, for: app.id) }
            )) {
                Text("System output · \(mixer.outputName)").tag("")
                ForEach(mixer.devices.devices.filter(\.hasOutput)) { device in
                    Text(device.name).tag(device.uid)
                }
                if let uid = mixer.sound(app.id).outputDeviceUID,
                   !mixer.devices.devices.contains(where: { $0.uid == uid && $0.hasOutput }) {
                    Text(mixer.outputLabel(app.id)).tag(uid).disabled(true)
                }
            }.pickerStyle(.inline).labelsHidden()
        } label: {
            Label(mixer.outputLabel(app.id), systemImage: "hifispeaker")
                .lineLimit(1)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityLabel("Output for \(app.name)")
        .help("\(app.name) → \(mixer.outputLabel(app.id))")
    }
}

struct SystemAudioControls: View {
    let mixer: MixerStore
    @Binding var expanded: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        VStack(spacing: 0) {
            Button { expanded.toggle() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold)).frame(width: 8)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .animation(revealAnimation, value: expanded)
                    Label("System devices", systemImage: "speaker.wave.2")
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                }
                .padding(.horizontal, 16)
                .frame(height: MixerLayout.headerHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("System devices")
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            VerticalRevealLayout(progress: expanded ? 1 : 0) {
                deviceControls
                    // Native menus and sliders keep their full size and do not
                    // inherit the reveal animation when hardware values update.
                    .transaction { $0.animation = nil }
            }
            .clipped()
            .allowsHitTesting(expanded)
            .accessibilityHidden(!expanded)
            .animation(revealAnimation, value: expanded)
        }
    }

    private var revealAnimation: Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.22)
    }

    private var deviceControls: some View {
        VStack(spacing: 16) {
            ForEach(SystemAudioRole.allCases) { role in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: role.symbol)
                            .foregroundStyle(.secondary)
                            .frame(width: 18)
                        Text(role.rawValue)
                            .frame(width: 86, alignment: .leading)
                        Menu {
                            Picker(role.rawValue, selection: Binding(
                                get: { mixer.devices.selected(role) },
                                set: { mixer.selectSystemDevice($0, role: role) }
                            )) {
                                if !mixer.devices.choices(role).contains(where: { $0.id == mixer.devices.selected(role) }) {
                                    Text("Unavailable").tag(mixer.devices.selected(role))
                                }
                                ForEach(mixer.devices.choices(role)) { device in
                                    Text(device.name).tag(device.id)
                                }
                            }.pickerStyle(.inline).labelsHidden()
                        } label: {
                            HStack(spacing: 6) {
                                Text(mixer.devices.choices(role).first(where: { $0.id == mixer.devices.selected(role) })?.name ?? "Unavailable")
                                    .lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 9).padding(.vertical, 6)
                            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                        }
                        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                        .foregroundStyle(.primary)
                        .frame(maxWidth: 240)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .accessibilityLabel("System \(role.rawValue.lowercased()) device")
                        .disabled(mixer.devices.choices(role).isEmpty)
                    }
                    if role != .alerts,
                       let device = mixer.devices.devices.first(where: { $0.id == mixer.devices.selected(role) }) {
                        if let level = role == .input ? device.inputVolume : device.outputVolume {
                            HStack {
                                Slider(value: Binding(get: { Double(level) }, set: { mixer.setSystemVolume(Float($0), role: role) }), in: 0...1)
                                    .accessibilityLabel("System \(role.rawValue.lowercased()) volume")
                                Text("\(Int((level * 100).rounded()))%")
                                    .monospacedDigit().frame(width: 36, alignment: .trailing)
                            }
                        } else {
                            Text("Volume controlled by device").foregroundStyle(.secondary).padding(.leading, 26)
                        }
                    }
                }
            }
        }.font(.system(size: 12))
            .padding(.horizontal, 16).padding(.bottom, 18)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Animates a numeric reveal fraction while always measuring and placing the
/// content at its natural height. No zero/nil frame switch or measurement-state
/// feedback loop, and interrupted animations continue from the current fraction.
private struct VerticalRevealLayout: Layout {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let size = content.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: size.width, height: size.height * min(1, max(0, progress)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading,
                             proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}

import SwiftUI

struct AppDetailView: View {
    let app: AudioApplication
    let mixer: MixerStore
    @State private var showingSavePreset = false
    @State private var presetBands: [Double] = []
    @State private var presetToDelete: SavedSoundPreset?
    @State private var deleteError: String?
    private let labels = ["32", "64", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
    private var sound: AppSoundSettings { mixer.sound(app.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                AppIcon(icon: app.icon, size: 22)
                Text(app.name).font(.headline)
                Spacer()
            }
            .padding(.horizontal, 24).frame(height: MixerLayout.headerHeight)
            Divider().opacity(0.5)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    outputSection
                        .padding(.horizontal, 24).padding(.vertical, 20)
                    Divider().opacity(0.5)
                    equalizerSection
                        .padding(.horizontal, 24).padding(.vertical, 20)
                    Divider().opacity(0.5)
                    balanceSection
                        .padding(.horizontal, 24).padding(.vertical, 20)
                }
            }
        }
        .sheet(isPresented: $showingSavePreset) {
            SavePresetSheet(mixer: mixer, bands: presetBands)
        }
        .alert("Delete preset?", isPresented: Binding(
            get: { presetToDelete != nil },
            set: { if !$0 { presetToDelete = nil } }
        ), presenting: presetToDelete) { preset in
            Button("Cancel", role: .cancel) { presetToDelete = nil }
            Button("Delete", role: .destructive) {
                do { try mixer.deletePreset(preset.id) }
                catch { deleteError = error.localizedDescription }
                presetToDelete = nil
            }
        } message: { preset in
            Text("Delete “\(preset.name)”? Current app EQ settings will stay unchanged.")
        }
        .alert("Couldn’t delete preset", isPresented: Binding(
            get: { deleteError != nil }, set: { if !$0 { deleteError = nil } }
        )) {
            Button("OK") { deleteError = nil }
        } message: { Text(deleteError ?? "") }
    }

    private var outputSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Output").font(.subheadline.weight(.medium))
                Spacer()
                AppOutputMenu(app: app, mixer: mixer)
            }
            if mixer.sound(app.id).outputDeviceUID != nil, mixer.destination(app.id) == nil {
                Text("Routing paused. The app uses its original output until this device reconnects.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var equalizerSection: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("Equalizer").font(.subheadline.weight(.medium))
                Spacer()
                Menu("Presets") {
                    ForEach(SoundPreset.allCases) { preset in
                        Toggle(preset.rawValue, isOn: Binding(
                            get: { mixer.matchesEQ(app.id, bands: preset.bands) },
                            set: { if $0 { mixer.update(app.id) { $0.bands = preset.bands } } }
                        ))
                    }
                    if !mixer.savedPresets.isEmpty {
                        Divider()
                        ForEach(mixer.savedPresets) { preset in
                            Toggle(preset.name, isOn: Binding(
                                get: { mixer.matchesEQ(app.id, bands: preset.bands) },
                                set: { if $0 { mixer.update(app.id) { $0.bands = preset.bands } } }
                            ))
                        }
                    }
                    Divider()
                    Button("Save preset…", action: beginSavePreset)
                        .disabled(!mixer.hasUnsavedEQ(app.id))
                    if !mixer.savedPresets.isEmpty {
                        Menu("Delete preset") {
                            ForEach(mixer.savedPresets) { preset in
                                Button(preset.name, role: .destructive) { presetToDelete = preset }
                            }
                        }
                    }
                }.fixedSize()
                Toggle("Processing", isOn: Binding(get: { mixer.armedIDs.contains(app.id) }, set: { enabled in
                    if enabled { mixer.enable(app) } else { mixer.disable(app.id) }
                })).toggleStyle(.switch).labelsHidden().controlSize(.small)
                    .help("\(app.name): \(mixer.status(app.id))")
            }
            HStack(alignment: .top, spacing: 0) {
                ForEach(0..<10) { index in
                    VStack(spacing: 7) {
                        Text(String(format: "%+.0f", sound.bands[index]))
                            .font(.system(size: 10).monospacedDigit()).foregroundStyle(.secondary)
                            .frame(width: 34)
                        NativeVerticalSlider(value: Binding(get: { mixer.sound(app.id).bands[index] }, set: { value in
                            mixer.update(app.id) { $0.bands[index] = value }
                        }), range: -12...12, label: "\(labels[index]) hertz")
                            .frame(width: 28, height: 170)
                        Text(labels[index]).font(.system(size: 10)).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity)
                }
            }
            HStack {
                if mixer.hasUnsavedEQ(app.id) {
                    Button("Save preset…", action: beginSavePreset)
                        .buttonStyle(.borderless).font(.caption)
                }
                Spacer()
                Button("Reset EQ") { mixer.update(app.id) { $0.bands = Array(repeating: 0, count: 10) } }
                    .buttonStyle(.borderless).font(.caption)
            }
        }
    }

    private var balanceSection: some View {
        HStack(spacing: 10) {
            Text("Balance").font(.caption).foregroundStyle(.secondary)
            Text("L").font(.caption2).foregroundStyle(.tertiary)
            Slider(value: Binding(get: { mixer.sound(app.id).balance }, set: { value in
                mixer.update(app.id) { $0.balance = value }
            }), in: -1...1).frame(maxWidth: .infinity).accessibilityLabel("Stereo balance")
            Text("R").font(.caption2).foregroundStyle(.tertiary)
            Button { mixer.update(app.id) { $0.balance = 0 } } label: { Image(systemName: "arrow.counterclockwise") }
                .buttonStyle(.borderless).help("Center balance")
        }
    }

    private func beginSavePreset() {
        presetBands = sound.bands
        showingSavePreset = true
    }
}

private struct SavePresetSheet: View {
    let mixer: MixerStore
    let bands: [Double]
    @State private var name = ""
    @State private var saveError: String?
    @FocusState private var nameFocused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Save preset").font(.headline)
            TextField("Preset name", text: $name)
                .textFieldStyle(.roundedBorder).focused($nameFocused)
                .onSubmit(save)
            if let error = saveError ?? (name.isEmpty ? nil : mixer.presetNameError(name)) {
                Text(error).font(.caption).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save", action: save).keyboardShortcut(.defaultAction)
                    .disabled(mixer.presetNameError(name) != nil)
            }
        }.padding(24).frame(width: 340)
        .onAppear { nameFocused = true }
        .onChange(of: name) { _, _ in saveError = nil }
    }

    private func save() {
        guard mixer.presetNameError(name) == nil else { return }
        do {
            try mixer.savePreset(name: name, bands: bands)
            dismiss()
        } catch { saveError = error.localizedDescription }
    }
}

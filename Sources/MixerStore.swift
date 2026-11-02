import AppKit
import CoreAudio
import Observation

@MainActor @Observable
final class MixerStore {
    var applications: [AudioApplication] = []
    var selectedID: String?
    var settings: [String: AppSoundSettings] = [:]
    var armedIDs: Set<String> = []
    var enabledIDs: Set<String> = []
    var startingIDs: Set<String> = []
    var failedIDs: Set<String> = []
    var meters: [String: Float] = [:]
    var outputName = "Output"
    var notice: String?
    var search = ""
    private(set) var isPoweredOn = true
    private(set) var savedPresets: [SavedSoundPreset] = []
    private let presetsKey = "savedEQPresets.v1"
    private var routes: [String: any AppAudioRouting] = [:]
    private var starts: [String: Task<Void, Never>] = [:]
    private var refreshTimer: Timer?
    private var meterTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var processListener: AudioObjectPropertyListenerBlock?
    private var outputID: AudioObjectID = 0
    private var outputRate: Double = 0
    private var sleeping = false
    private let persistenceKey = "appSoundSettings.v1"
    private let armedKey = "armedApplications.v1"
    private let preferences: UserDefaults
    private let inventory: @MainActor () -> [AudioApplication]
    private let makeRoute: @MainActor () -> any AppAudioRouting
    private let monitorHardware: Bool

    var visibleApps: [AudioApplication] {
        applications.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
    }
    var selectedApp: AudioApplication? { applications.first { $0.id == selectedID } }

    init(preferences: UserDefaults = .standard, monitorHardware: Bool = true,
         inventory: @escaping @MainActor () -> [AudioApplication] = { Hardware.applications() },
         makeRoute: @escaping @MainActor () -> any AppAudioRouting = { ProcessAudioRoute() }) {
        self.preferences = preferences
        self.monitorHardware = monitorHardware
        self.inventory = inventory
        self.makeRoute = makeRoute
        if let data = preferences.data(forKey: persistenceKey),
           let saved = try? JSONDecoder().decode([String: AppSoundSettings].self, from: data) {
            settings = saved.mapValues(\.validated)
        }
        if let data = preferences.data(forKey: presetsKey),
           let saved = try? JSONDecoder().decode([SavedSoundPreset].self, from: data) {
            savedPresets = saved.filter { !$0.name.isEmpty && $0.bands.count == 10 && $0.bands.allSatisfy { $0.isFinite && (-12...12).contains($0) } }
        }
        isPoweredOn = preferences.object(forKey: "mixerPower.v1") as? Bool ?? true
        armedIDs = Set(preferences.stringArray(forKey: armedKey) ?? [])
        refresh()
        guard monitorHardware else { return }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        meterTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                for (id, route) in self.routes { self.meters[id] = route.peak }
            }
        }
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.refresh() }
        }
        processListener = listener
        var property = Hardware.address(kAudioHardwarePropertyProcessObjectList)
        AudioObjectAddPropertyListenerBlock(Hardware.system, &property, .main, listener)
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            })
        }
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification,
            object: nil, queue: .main) { [weak self] _ in Task { @MainActor in
                self?.sleeping = true
                self?.stopRoutes()
            } })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
            object: nil, queue: .main) { [weak self] _ in Task { @MainActor in
                self?.sleeping = false
                self?.failedIDs.removeAll()
                self?.refresh()
            } })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
            object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.stopRoutes() } })
    }

    func refresh() {
        applications = inventory()
        if selectedID == nil || !applications.contains(where: { $0.id == selectedID }) { selectedID = applications.first?.id }
        guard !sleeping else { return }
        do {
            let current = monitorHardware ? try Hardware.defaultOutput() : AudioObjectID(1)
            let rate = monitorHardware ? (try? Hardware.value(current, kAudioDevicePropertyNominalSampleRate, initial: Double(0))) ?? 0 : 48000
            if current != outputID || rate != outputRate {
                stopRoutes()
                failedIDs.removeAll()
            }
            outputID = current; outputRate = rate
            outputName = monitorHardware ? try Hardware.string(current, kAudioObjectPropertyName) : "Test output"
            for (id, route) in routes {
                let processes = applications.first { $0.id == id }?.processes ?? []
                if Set(processes) != Set(route.processes) { detach(id) }
            }
            for app in applications where isPoweredOn && armedIDs.contains(app.id) && !failedIDs.contains(app.id) {
                if routes[app.id] == nil && !app.processes.isEmpty { connect(app) }
            }
        } catch {
            stopRoutes()
            outputName = "No output"
            notice = error.localizedDescription
        }
    }

    func sound(_ id: String) -> AppSoundSettings { settings[id] ?? AppSoundSettings() }

    func matchesEQ(_ id: String, bands: [Double]) -> Bool {
        let current = sound(id).bands
        return current.count == bands.count && zip(current, bands).allSatisfy { abs($0 - $1) < 0.000001 }
    }

    func hasUnsavedEQ(_ id: String) -> Bool {
        !SoundPreset.allCases.contains { matchesEQ(id, bands: $0.bands) }
            && !savedPresets.contains { matchesEQ(id, bands: $0.bands) }
    }

    func presetNameError(_ rawName: String) -> String? {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 64 else { return PresetSaveError.invalidName.localizedDescription }
        let names = SoundPreset.allCases.map(\.rawValue) + savedPresets.map(\.name)
        return names.contains { $0.localizedCaseInsensitiveCompare(name) == .orderedSame }
            ? PresetSaveError.duplicateName.localizedDescription : nil
    }

    @discardableResult
    func savePreset(name rawName: String, bands: [Double]) throws -> SavedSoundPreset {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 64 else { throw PresetSaveError.invalidName }
        guard presetNameError(name) == nil else { throw PresetSaveError.duplicateName }
        guard bands.count == 10, bands.allSatisfy({ $0.isFinite && (-12...12).contains($0) }) else {
            throw PresetSaveError.invalidBands
        }
        let preset = SavedSoundPreset(id: UUID(), name: name, bands: bands)
        let next = (savedPresets + [preset]).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let data = try JSONEncoder().encode(next)
        preferences.set(data, forKey: presetsKey)
        savedPresets = next
        return preset
    }

    func deletePreset(_ id: SavedSoundPreset.ID) throws {
        let next = savedPresets.filter { $0.id != id }
        let data = try JSONEncoder().encode(next)
        preferences.set(data, forKey: presetsKey)
        savedPresets = next
    }

    /// A control change is intent to use that setting, including before an audio process exists.
    func update(_ id: String, _ change: (inout AppSoundSettings) -> Void) {
        var value = sound(id)
        change(&value)
        settings[id] = value.validated
        routes[id]?.apply(value.validated)
        if let data = try? JSONEncoder().encode(settings) { preferences.set(data, forKey: persistenceKey) }
        armedIDs.insert(id)
        failedIDs.remove(id)
        persistArmed()
        if let app = applications.first(where: { $0.id == id }), routes[id] == nil, !app.processes.isEmpty, !sleeping { connect(app) }
    }

    func enable(_ app: AudioApplication) {
        armedIDs.insert(app.id)
        failedIDs.remove(app.id)
        persistArmed()
        if !app.processes.isEmpty && !sleeping { connect(app) }
    }

    private func connect(_ app: AudioApplication) {
        guard isPoweredOn, !sleeping, routes[app.id] == nil else { return }
        notice = nil
        let route = makeRoute()
        route.onInterruption = { [weak self, weak route] in
            guard let self, let route, self.routes[app.id] === route else { return }
            self.detach(app.id)
            // A device reconfiguration can be retried on the next inventory refresh.
        }
        routes[app.id] = route
        startingIDs.insert(app.id)
        starts[app.id] = Task { [weak self] in
            guard let self else { return }
            do {
                try await route.start(processes: app.processes, settings: sound(app.id))
                guard !Task.isCancelled, routes[app.id] === route else { return }
                enabledIDs.insert(app.id)
            } catch is CancellationError {
            } catch {
                if routes[app.id] === route {
                    routes.removeValue(forKey: app.id)
                    failedIDs.insert(app.id)
                    notice = error.localizedDescription
                }
            }
            guard !Task.isCancelled else { return }
            startingIDs.remove(app.id)
            starts.removeValue(forKey: app.id)
        }
    }

    func disable(_ id: String) {
        armedIDs.remove(id)
        failedIDs.remove(id)
        persistArmed()
        detach(id)
    }
    private func detach(_ id: String) {
        starts.removeValue(forKey: id)?.cancel()
        routes.removeValue(forKey: id)?.stop()
        startingIDs.remove(id); enabledIDs.remove(id); meters.removeValue(forKey: id)
    }
    private func stopRoutes() { for id in Array(routes.keys) { detach(id) } }
    private func persistArmed() { preferences.set(Array(armedIDs).sorted(), forKey: armedKey) }
    func stopAll() { armedIDs.removeAll(); persistArmed(); stopRoutes() }

    /// Bypass retains every per-app setting and armed app for the next power-on.
    func setPower(_ enabled: Bool) {
        isPoweredOn = enabled
        preferences.set(enabled, forKey: "mixerPower.v1")
        failedIDs.removeAll()
        notice = nil
        if enabled { refresh() } else { stopRoutes() }
    }

    func status(_ id: String) -> String {
        if !isPoweredOn { return "Bypassed" }
        if failedIDs.contains(id) { return "Unavailable" }
        if enabledIDs.contains(id) { return sound(id).muted ? "Muted" : "On" }
        if armedIDs.contains(id) { return "Ready" }
        return "Off"
    }
}

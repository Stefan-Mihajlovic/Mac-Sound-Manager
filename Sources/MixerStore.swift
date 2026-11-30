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
    var outputName = "Output"
    private(set) var devices = AudioDeviceState()
    private var routeDestinations: [String: AudioDestination] = [:]
    private var routeProcesses: [String: Set<AudioObjectID>] = [:]
    private var deviceObservation: AudioDeviceObservation?
    private var observedDevices: [AudioObjectID] = []
    private let readDevices: @MainActor () throws -> AudioDeviceState
    var notice: String?
    var search = ""
    private(set) var isPoweredOn = true
    private(set) var savedPresets: [SavedSoundPreset] = []
    private let presetsKey = "savedEQPresets.v1"
    private var routes: [String: any AppAudioRouting] = [:]
    private var starts: [String: Task<Void, Never>] = [:]
    private var refreshTimer: Timer?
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
    private var frontmostID: String?

    var visibleApps: [AudioApplication] {
        applications.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
    }
    var selectedApp: AudioApplication? { applications.first { $0.id == selectedID } }

    init(preferences: UserDefaults = .standard, monitorHardware: Bool = true,
         inventory: @escaping @MainActor () -> [AudioApplication] = { Hardware.applications() },
         readDevices: (@MainActor () throws -> AudioDeviceState)? = nil,
         makeRoute: @escaping @MainActor () -> any AppAudioRouting = { ProcessAudioRoute() }) {
        self.preferences = preferences
        self.monitorHardware = monitorHardware
        self.inventory = inventory
        self.readDevices = readDevices ?? { monitorHardware ? try Hardware.deviceState() : .fixture }
        self.makeRoute = makeRoute
        if monitorHardware { frontmostID = Self.currentFrontmostID() }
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
        updateAudioMonitoring()
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setFrontmostApplication(Self.currentFrontmostID()) }
            })
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            })
        }
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification,
            object: nil, queue: .main) { [weak self] _ in Task { @MainActor in
                self?.sleeping = true
                self?.stopRoutes()
                self?.updateAudioMonitoring()
            } })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
            object: nil, queue: .main) { [weak self] _ in Task { @MainActor in
                self?.sleeping = false
                self?.setFrontmostApplication(Self.currentFrontmostID())
                self?.failedIDs.removeAll()
                self?.refresh()
                self?.updateAudioMonitoring()
            } })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
            object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.stopRoutes() } })
    }

    private func updateAudioMonitoring() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        var property = Hardware.address(kAudioHardwarePropertyProcessObjectList)
        if let processListener {
            AudioObjectRemovePropertyListenerBlock(Hardware.system, &property, .main, processListener)
            self.processListener = nil
        }
        // Off/sleep must stop background discovery as well as the audio engines.
        // App launch/exit notifications and manual refresh still update the list.
        guard monitorHardware, isPoweredOn, !sleeping else { return }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshAudioActivity() }
        }
        refreshTimer?.tolerance = 0.2
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.refreshAudioActivity() }
        }
        processListener = listener
        AudioObjectAddPropertyListenerBlock(Hardware.system, &property, .main, listener)
    }

    func refreshAudioActivity() {
        // A timer/listener callback may already be queued when power is turned off.
        guard isPoweredOn, !sleeping else { return }
        refresh()
    }

    func refresh() {
        guard !sleeping else { return }
        let next = inventory()
        // Inventory returns fresh icons/values on every poll. Publish only meaningful
        // changes so an idle mixer does not rebuild its SwiftUI list every second.
        if !applications.elementsEqual(next, by: { old, new in
            old.id == new.id && old.name == new.name && old.isPlaying == new.isPlaying
                && Set(old.processes) == Set(new.processes)
        }) {
            applications = next
        }
        if selectedID == nil || !applications.contains(where: { $0.id == selectedID }) { selectedID = applications.first?.id }
        refreshDevices()
    }

    func refreshDevices() {
        guard !sleeping else { return }
        do {
            let next = try readDevices()
            let current = next.output
            let rate = next.devices.first { $0.id == current }?.sampleRate ?? 0
            // Process taps follow the source's hardware format. Rebuild when its
            // default output changes, even if playback is pinned elsewhere.
            let captureChanged = current != outputID || rate != outputRate
            let topologyChanged = devices.devices.map(\.destination) != next.devices.map(\.destination)
            if captureChanged { stopRoutes() }
            if captureChanged || topologyChanged { failedIDs.removeAll() }
            outputID = current; outputRate = rate
            if devices != next { devices = next }
            let name = next.devices.first { $0.id == current }?.name ?? "No output"
            if outputName != name { outputName = name }
            observeDevices()
            for id in Array(routes.keys) {
                let processes = applications.first { $0.id == id }?.processes ?? []
                if Set(processes) != routeProcesses[id] || routeDestinations[id] != destination(id) {
                    detach(id)
                }
            }
            for app in applications where isPoweredOn && armedIDs.contains(app.id) && !failedIDs.contains(app.id) {
                if routes[app.id] == nil && !app.processes.isEmpty { connect(app) }
            }
        } catch {
            stopRoutes()
            notice = error.localizedDescription
        }
    }

    private func observeDevices() {
        guard monitorHardware else { return }
        let ids = devices.devices.map(\.id).sorted()
        guard deviceObservation == nil || ids != observedDevices else { return }
        observedDevices = ids
        deviceObservation = AudioDeviceObservation(devices: ids) { [weak self] in
            Task { @MainActor in self?.refreshDevices() }
        }
    }

    func destination(_ id: String) -> AudioDestination? {
        let uid = sound(id).outputDeviceUID
        return devices.devices.first {
            $0.hasOutput && (uid == nil ? $0.id == devices.output : $0.uid == uid)
        }?.destination
    }

    func outputLabel(_ id: String) -> String {
        guard let uid = sound(id).outputDeviceUID else { return "System output" }
        if let device = devices.devices.first(where: { $0.uid == uid && $0.hasOutput }) { return device.name }
        return "\(sound(id).outputDeviceName ?? "Selected device") · disconnected"
    }

    func selectOutput(_ uid: String?, for id: String) {
        guard uid == nil || devices.devices.contains(where: { $0.uid == uid && $0.hasOutput }) else { return }
        update(id) {
            $0.outputDeviceUID = uid
            $0.outputDeviceName = devices.devices.first { $0.uid == uid }?.name
        }
    }

    func selectSystemDevice(_ id: AudioObjectID, role: SystemAudioRole) {
        do { try Hardware.setDefaultDevice(id, role: role); refreshDevices() }
        catch { notice = error.localizedDescription }
    }

    func setSystemVolume(_ level: Float, role: SystemAudioRole) {
        guard role != .alerts else { return }
        do {
            try Hardware.setVolume(level, id: devices.selected(role),
                scope: role == .input ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput)
            refreshDevices()
        } catch { notice = error.localizedDescription }
    }

    func sound(_ id: String) -> AppSoundSettings { settings[id] ?? AppSoundSettings() }

    private static func currentFrontmostID() -> String? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        return app.bundleIdentifier ?? app.bundleURL?.path ?? "pid:\(app.processIdentifier)"
    }

    func setFrontmostApplication(_ id: String?) {
        let previous = frontmostID
        guard previous != id else { return }
        frontmostID = id
        for (appID, route) in routes where sound(appID).backgroundVolume != nil {
            if previous == nil || id == nil || appID == previous || appID == id {
                route.apply(playbackSettings(appID))
            }
        }
    }

    private func playbackSettings(_ id: String) -> AppSoundSettings {
        var value = sound(id)
        if let frontmostID, frontmostID != id {
            value.volume *= value.backgroundVolume ?? 1
        }
        return value
    }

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
        let previous = sound(id)
        var value = previous
        change(&value)
        settings[id] = value.validated
        if previous.outputDeviceUID != value.outputDeviceUID { detach(id) }
        else { routes[id]?.apply(playbackSettings(id)) }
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
        guard isPoweredOn, !sleeping, routes[app.id] == nil,
              let target = destination(app.id) else { return }
        notice = nil
        let route = makeRoute()
        route.onInterruption = { [weak self, weak route] in
            guard let self, let route, self.routes[app.id] === route else { return }
            self.detach(app.id)
            // A device reconfiguration can be retried on the next inventory refresh.
        }
        routes[app.id] = route
        routeDestinations[app.id] = target
        routeProcesses[app.id] = Set(app.processes)
        startingIDs.insert(app.id)
        starts[app.id] = Task { [weak self] in
            guard let self, !Task.isCancelled, isPoweredOn, routes[app.id] === route else { return }
            do {
                try await route.start(processes: app.processes, settings: playbackSettings(app.id), outputDeviceID: target.id)
                guard !Task.isCancelled, routes[app.id] === route else { return }
                enabledIDs.insert(app.id)
            } catch is CancellationError {
            } catch {
                if routes[app.id] === route {
                    route.stop()
                    routes.removeValue(forKey: app.id)
                    routeDestinations.removeValue(forKey: app.id)
                    routeProcesses.removeValue(forKey: app.id)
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
        routeProcesses.removeValue(forKey: id)
        routeDestinations.removeValue(forKey: id)
        starts.removeValue(forKey: id)?.cancel()
        routes.removeValue(forKey: id)?.stop()
        startingIDs.remove(id); enabledIDs.remove(id)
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
        updateAudioMonitoring()
    }

    func status(_ id: String) -> String {
        if !isPoweredOn { return "Off" }
        if armedIDs.contains(id), destination(id) == nil { return "Waiting for output" }
        if failedIDs.contains(id) { return "Unavailable" }
        if enabledIDs.contains(id) { return sound(id).muted ? "Muted" : "On" }
        if armedIDs.contains(id) { return "Ready" }
        return "Off"
    }
}

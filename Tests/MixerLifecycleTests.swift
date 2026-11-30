import AppKit
import CoreAudio
import Observation

@MainActor final class InventoryChangeCounter { var value = 0 }

@MainActor final class TestRoute: AppAudioRouting {
    var processes: [AudioObjectID] = []
    var peak: Float = 0
    var onInterruption: (() -> Void)?
    var received = AppSoundSettings()
    var stopped = false
    var outputDeviceID: AudioObjectID = 0
    func start(processes: [AudioObjectID], settings: AppSoundSettings, outputDeviceID: AudioObjectID) async throws {
        self.processes = processes; received = settings
        self.outputDeviceID = outputDeviceID
    }
    func apply(_ settings: AppSoundSettings) { received = settings }
    func stop() { stopped = true }
}

@main struct MixerLifecycleTests {
    @MainActor static func main() async {
        let suite = "SoundManager.tests.\(UUID().uuidString)"
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        var apps = [AudioApplication(id: "test.music", name: "Music", icon: nil, processes: [])]
        var made: [TestRoute] = []
        var inventoryReads = 0
        let mixer = MixerStore(preferences: prefs, monitorHardware: false, inventory: {
            inventoryReads += 1
            return apps
        }, makeRoute: {
            let route = TestRoute(); made.append(route); return route
        })
        precondition(mixer.applications.count == 1, "An open app without audio must be visible")
        // Repeated inventory checks must not invalidate a view observing the list.
        let inventoryChanges = InventoryChangeCounter()
        withObservationTracking { _ = mixer.applications } onChange: {
            MainActor.assumeIsolated { inventoryChanges.value += 1 }
        }
        mixer.refresh()
        precondition(inventoryChanges.value == 0, "Unchanged inventory must not redraw the mixer")
        apps[0].isPlaying = true
        mixer.refresh()
        precondition(inventoryChanges.value == 1 && mixer.applications[0].isPlaying, "Playback changes must still reach views")
        mixer.update("test.music") { $0.volume = 0.35; $0.muted = true; $0.bands[0] = 4 }
        precondition(made.isEmpty && mixer.armedIDs.contains("test.music"), "An idle setting must queue without opening a tap")
        apps[0].processes = [123]
        mixer.refresh()
        await Task.yield()
        precondition(made.count == 1 && made[0].received.volume == 0.35 && made[0].received.muted)
        precondition(made[0].received.bands[0] == 4, "The first route must receive all prepared settings")
        mixer.update("test.music") { $0.volume = 0.7 }
        precondition(made[0].received.volume == 0.7, "Live edits must reach the existing route")
        apps[0].processes = [456]
        mixer.refresh()
        await Task.yield()
        precondition(made.count == 2 && made[0].stopped && made[1].received.volume == 0.7)
        mixer.setPower(false)
        let readsWhileOff = inventoryReads
        for _ in 0..<20 { mixer.refreshAudioActivity() }
        precondition(inventoryReads == readsWhileOff, "Off must ignore background/queued audio refreshes")
        precondition(made.last!.stopped && mixer.armedIDs.contains("test.music"))
        precondition(mixer.sound("test.music").volume == 0.7, "Power-off must preserve saved settings")
        mixer.update("test.music") { $0.volume = 0.45; $0.balance = -0.25 }
        mixer.refresh()
        await Task.yield()
        precondition(made.count == 2, "Power-off must prevent reconnection, including control edits")
        let offRestored = MixerStore(preferences: prefs, monitorHardware: false, inventory: { apps }, makeRoute: {
            fatalError("A mixer reopened while off must not create routes")
        })
        precondition(!offRestored.isPoweredOn && offRestored.sound("test.music").volume == 0.45)
        mixer.setPower(true)
        await Task.yield()
        let readsWhileOn = inventoryReads
        mixer.refreshAudioActivity()
        precondition(inventoryReads == readsWhileOn + 1, "On must resume audio discovery")
        await Task.yield()
        precondition(made.count == 3 && made[2].received.volume == 0.45 && made[2].received.balance == -0.25)
        mixer.update("test.music") { $0.volume = 0.7 }
        apps = []
        mixer.refresh()
        precondition(made.last!.stopped && mixer.armedIDs.contains("test.music"), "App exit must stop capture but keep the prepared preference")
        let restored = MixerStore(preferences: prefs, monitorHardware: false, inventory: { [] }, makeRoute: { TestRoute() })
        precondition(restored.armedIDs.contains("test.music") && restored.sound("test.music").volume == 0.7)
        restored.stopAll()
        precondition(restored.armedIDs.isEmpty)
        let parent = Hardware.outerApplicationURL(URL(fileURLWithPath: "/Applications/Microsoft Edge.app/Contents/Frameworks/Microsoft Edge Helper.app/Contents/MacOS/helper"))
        precondition(parent?.path == "/Applications/Microsoft Edge.app", "Helpers must map to the outer app")
        precondition(Hardware.outerApplicationURL(URL(fileURLWithPath: "/usr/bin/afplay")) == nil)
        let presetApp = "test.presets"
        precondition(!restored.hasUnsavedEQ(presetApp), "Flat must not offer a redundant save")
        restored.update(presetApp) { $0.volume = 0.25; $0.balance = -0.5; $0.muted = true }
        precondition(!restored.hasUnsavedEQ(presetApp), "Only EQ edits count as preset changes")
        restored.update(presetApp) { $0.bands = SoundPreset.bass.bands }
        precondition(!restored.hasUnsavedEQ(presetApp))
        restored.update(presetApp) { $0.bands[3] += 0.25 }
        precondition(restored.hasUnsavedEQ(presetApp), "Editing an applied preset must allow saving")
        let curve = restored.sound(presetApp).bands
        let saved = try! restored.savePreset(name: "  My bass  ", bands: curve)
        precondition(saved.name == "My bass" && !restored.hasUnsavedEQ(presetApp))
        restored.update(presetApp) { $0.bands[0] -= 0.5 }
        precondition(restored.hasUnsavedEQ(presetApp), "Editing a custom preset must allow another save")
        precondition(restored.savedPresets[0].bands == curve, "Editing EQ must not mutate the saved curve")
        for invalidName in ["", "  ", "MY BASS", "Flat", String(repeating: "x", count: 65)] {
            do { try restored.savePreset(name: invalidName, bands: curve); preconditionFailure("Invalid/duplicate name accepted") }
            catch { }
        }
        do { try restored.savePreset(name: "Invalid", bands: [Double.nan]); preconditionFailure("Invalid bands accepted") }
        catch { }
        let presetReload = MixerStore(preferences: prefs, monitorHardware: false, inventory: { [] }, makeRoute: { TestRoute() })
        precondition(presetReload.savedPresets.count == 1 && presetReload.savedPresets[0].id == saved.id)
        presetReload.update(presetApp) { $0.bands = presetReload.savedPresets[0].bands }
        precondition(!presetReload.hasUnsavedEQ(presetApp))
        precondition(presetReload.sound(presetApp).volume == 0.25 && presetReload.sound(presetApp).balance == -0.5 && presetReload.sound(presetApp).muted)
        presetReload.update("another.app") { $0.bands = presetReload.savedPresets[0].bands }
        precondition(presetReload.sound("another.app").bands == curve && presetReload.sound("another.app").volume == 1)
        let kept = try! presetReload.savePreset(name: "Keep me", bands: SoundPreset.bass.bands)
        try! presetReload.deletePreset(saved.id)
        precondition(presetReload.savedPresets.map(\.id) == [kept.id], "Delete only the chosen preset")
        precondition(presetReload.sound(presetApp).bands == curve && presetReload.sound("another.app").bands == curve,
                     "Deleting a preset must leave applied EQ unchanged")
        precondition(presetReload.hasUnsavedEQ(presetApp), "A deleted curve can be saved again")
        let afterDelete = MixerStore(preferences: prefs, monitorHardware: false, inventory: { [] }, makeRoute: { TestRoute() })
        precondition(afterDelete.savedPresets.map(\.id) == [kept.id], "Deletion must survive restart")
        try! afterDelete.deletePreset(kept.id)
        try! afterDelete.deletePreset(kept.id)
        precondition(afterDelete.savedPresets.isEmpty)
        let queuedRoute = TestRoute()
        let queuedMixer = MixerStore(preferences: prefs, monitorHardware: false, inventory: {
            [AudioApplication(id: "test.queued", name: "Queued", icon: nil, processes: [789])]
        }, makeRoute: { queuedRoute })
        queuedMixer.update("test.queued") { $0.volume = 0.5 }
        queuedMixer.setPower(false)
        await Task.yield()
        precondition(queuedRoute.stopped && queuedRoute.processes.isEmpty && queuedMixer.enabledIDs.isEmpty,
                     "Power-off must cancel a queued start before it opens an audio tap")
        await routingChecks()
        await backgroundVolumeChecks()
        print("Preset checks passed: change detection, EQ-only scope, name validation, immutable snapshots, persistence, reuse across apps and deletion without changing applied EQ.")
        print("Mixer lifecycle checks passed: idle inventory, prepared settings, first route, live update, process replacement, close/reopen persistence, bypass, helper ownership.")
    }

    @MainActor static func backgroundVolumeChecks() async {
        let suite = "SoundManager.background.\(UUID().uuidString)"
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let apps = [AudioApplication(id: "music", name: "Music", icon: nil, processes: [11]),
                    AudioApplication(id: "game", name: "Game", icon: nil, processes: [22])]
        var routes = [TestRoute]()
        let mixer = MixerStore(preferences: prefs, monitorHardware: false, inventory: { apps }, makeRoute: {
            let route = TestRoute()
            routes.append(route)
            return route
        })
        mixer.setFrontmostApplication("music")
        mixer.update("music") { $0.volume = 1.5; $0.backgroundVolume = 0.5 }
        mixer.update("game") { $0.volume = 0.8; $0.backgroundVolume = 0.25 }
        await Task.yield()
        precondition(routes[0].received.volume == 1.5 && routes[1].received.volume == 0.2)
        mixer.setFrontmostApplication("game")
        precondition(routes[0].received.volume == 0.75 && routes[1].received.volume == 0.8)
        mixer.update("music") { $0.volume = 1; $0.muted = true }
        precondition(routes[0].received.volume == 0.5 && routes[0].received.muted)
        mixer.setFrontmostApplication("music")
        precondition(routes.count == 2 && routes[0].received.volume == 1 && routes[0].received.muted)
        mixer.update("game") { $0.backgroundVolume = 0 }
        precondition(routes[1].received.volume == 0)
        mixer.setPower(false)
        let restored = MixerStore(preferences: prefs, monitorHardware: false, inventory: { apps })
        precondition(restored.sound("game").volume == 0.8 && restored.sound("game").backgroundVolume == 0)
        print("Background volume checks passed: route startup, focus changes, independent gain, mute, persistence.")
    }

    @MainActor static func routingChecks() async {
        let suite = "SoundManager.routing.\(UUID().uuidString)"
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let speaker = AudioDevice(id: 1, uid: "speakers", name: "Speakers")
        let usb = AudioDevice(id: 2, uid: "usb", name: "USB headphones", sampleRate: 44100)
        var state = AudioDeviceState(devices: [speaker, usb], output: 1)
        let apps = [AudioApplication(id: "music", name: "Music", icon: nil, processes: [11]),
                    AudioApplication(id: "chat", name: "Chat", icon: nil, processes: [22])]
        var routes: [TestRoute] = []
        let mixer = MixerStore(preferences: prefs, monitorHardware: false, inventory: { apps }, readDevices: { state }, makeRoute: {
            let route = TestRoute(); routes.append(route); return route
        })
        mixer.selectOutput("usb", for: "music")
        mixer.enable(apps[1])
        mixer.refreshDevices()
        precondition(routes.count == 2, "Hardware callbacks must not replace queued starts")
        await Task.yield()
        precondition(routes[0].outputDeviceID == 2 && routes[1].outputDeviceID == 1, "Apps must route independently")
        mixer.update("music") { $0.volume = 0.4; $0.bands[0] = 3 }
        state.devices[1].outputVolume = 0.6
        mixer.refreshDevices()
        precondition(routes.count == 2 && routes[0].received.volume == 0.4, "Gain and hardware volume changes must not restart capture")
        mixer.selectOutput("missing", for: "music")
        precondition(mixer.sound("music").outputDeviceUID == "usb", "Reject unavailable selections")
        state.devices = [speaker]
        mixer.refreshDevices()
        precondition(routes[0].stopped && !routes[1].stopped && mixer.status("music") == "Waiting for output")
        precondition(mixer.sound("music").outputDeviceUID == "usb", "Disconnect must retain device preference")
        state.devices.append(AudioDevice(id: 8, uid: "usb", name: "USB headphones", sampleRate: 44100))
        mixer.refreshDevices()
        await Task.yield()
        precondition(routes.count == 3 && routes[2].outputDeviceID == 8 && routes[2].received.bands[0] == 3,
                     "Reconnect must resolve persistent UID to new hardware ID and restore DSP")
        state.devices[1].sampleRate = 48000
        mixer.refreshDevices()
        await Task.yield()
        precondition(routes.count == 4 && routes[2].stopped && !routes[1].stopped, "Only the changed destination must restart")
        mixer.selectOutput(nil, for: "music")
        await Task.yield()
        precondition(routes.count == 5 && routes[4].outputDeviceID == 1 && mixer.sound("music").outputDeviceUID == nil)
        mixer.setPower(false)
        mixer.selectOutput("usb", for: "music")
        state.output = 8
        mixer.refreshDevices()
        await Task.yield()
        precondition(routes.count == 5 && routes.allSatisfy(\.stopped), "Off must not create engines for device changes")
        let restored = MixerStore(preferences: prefs, monitorHardware: false, inventory: { apps }, readDevices: { state }, makeRoute: {
            fatalError("Restoring Off must not open a route")
        })
        precondition(restored.sound("music").outputDeviceUID == "usb" && restored.sound("music").volume == 0.4)
        mixer.setPower(true)
        await Task.yield()
        precondition(routes.count == 7 && routes.suffix(2).allSatisfy { $0.outputDeviceID == 8 })
        mixer.selectOutput("speakers", for: "music")
        mixer.selectOutput("usb", for: "music")
        await Task.yield()
        precondition(routes[7].stopped && routes[7].processes.isEmpty && routes[8].outputDeviceID == 8,
                     "Rapid switching must cancel stale queued starts")
        mixer.setPower(false)
        let oldData = Data(#"{"volume":0.5,"muted":false,"balance":0,"bands":[0,0,0,0,0,0,0,0,0,0]}"#.utf8)
        let old = try! JSONDecoder().decode(AppSoundSettings.self, from: oldData)
        precondition(old.outputDeviceUID == nil && old.backgroundVolume == nil && old.volume == 0.5, "Existing saved settings must migrate without loss")
        print("Routing checks passed: independent outputs, queued callbacks, live gain, disconnect/reconnect, sample rate changes, rapid switching, persistence and Off.")
    }
}

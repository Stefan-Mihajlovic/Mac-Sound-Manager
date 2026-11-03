import CoreAudio
import AudioToolbox
import Foundation

struct AudioDevice: Identifiable, Equatable {
    let id: AudioObjectID
    let uid: String
    let name: String
    var sampleRate: Double = 48000
    var hasOutput = true
    var hasInput = false
    var canDefaultOutput = true
    var canDefaultInput = false
    var canPlayAlerts = true
    var outputVolume: Float?
    var inputVolume: Float?

    var destination: AudioDestination { AudioDestination(id: id, uid: uid, sampleRate: sampleRate) }
}

struct AudioDestination: Equatable {
    let id: AudioObjectID
    let uid: String
    let sampleRate: Double
}

enum SystemAudioRole: String, CaseIterable, Identifiable {
    case output = "Output", input = "Input", alerts = "Sound effects"
    var id: Self { self }
    var symbol: String {
        switch self { case .output: return "hifispeaker"; case .input: return "mic"; case .alerts: return "bell" }
    }
    var selector: AudioObjectPropertySelector {
        switch self {
        case .output: return kAudioHardwarePropertyDefaultOutputDevice
        case .input: return kAudioHardwarePropertyDefaultInputDevice
        case .alerts: return kAudioHardwarePropertyDefaultSystemOutputDevice
        }
    }
}

struct AudioDeviceState: Equatable {
    var devices: [AudioDevice] = []
    var output: AudioObjectID = 0
    var input: AudioObjectID = 0
    var alerts: AudioObjectID = 0
    func selected(_ role: SystemAudioRole) -> AudioObjectID {
        switch role { case .output: return output; case .input: return input; case .alerts: return alerts }
    }
    func choices(_ role: SystemAudioRole) -> [AudioDevice] {
        devices.filter {
            switch role {
            case .output: return $0.hasOutput && $0.canDefaultOutput
            case .input: return $0.hasInput && $0.canDefaultInput
            case .alerts: return $0.hasOutput && $0.canPlayAlerts
            }
        }
    }
    static let fixture = AudioDeviceState(devices: [AudioDevice(id: 1, uid: "test", name: "Test output")], output: 1)
}

extension Hardware {
    static func hasStreams(_ id: AudioObjectID, scope: AudioObjectPropertyScope) -> Bool {
        var property = address(kAudioDevicePropertyStreams, scope: scope)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &property, 0, nil, &size) == noErr && size > 0
    }

    static func deviceState() throws -> AudioDeviceState {
        let devices = try objects(system, kAudioHardwarePropertyDevices).compactMap { id -> AudioDevice? in
            guard (try? value(id, kAudioDevicePropertyDeviceIsAlive, initial: UInt32(0))) == 1,
                  let uid = try? string(id, kAudioDevicePropertyDeviceUID), !uid.isEmpty,
                  let name = try? string(id, kAudioObjectPropertyName), name != "Mac Sound Manager capture" else { return nil }
            let output = hasStreams(id, scope: kAudioDevicePropertyScopeOutput)
            let input = hasStreams(id, scope: kAudioDevicePropertyScopeInput)
            guard output || input else { return nil }
            return AudioDevice(id: id, uid: uid, name: name,
                sampleRate: (try? value(id, kAudioDevicePropertyNominalSampleRate, initial: Double(0))) ?? 0,
                hasOutput: output, hasInput: input,
                canDefaultOutput: (try? value(id, kAudioDevicePropertyDeviceCanBeDefaultDevice, initial: UInt32(0), scope: kAudioDevicePropertyScopeOutput)) == 1,
                canDefaultInput: (try? value(id, kAudioDevicePropertyDeviceCanBeDefaultDevice, initial: UInt32(0), scope: kAudioDevicePropertyScopeInput)) == 1,
                canPlayAlerts: (try? value(id, kAudioDevicePropertyDeviceCanBeDefaultSystemDevice, initial: UInt32(0), scope: kAudioDevicePropertyScopeOutput)) == 1,
                outputVolume: volume(id, scope: kAudioDevicePropertyScopeOutput),
                inputVolume: volume(id, scope: kAudioDevicePropertyScopeInput))
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return AudioDeviceState(devices: devices,
            output: (try? defaultOutput()) ?? 0,
            input: (try? value(system, kAudioHardwarePropertyDefaultInputDevice, initial: AudioObjectID(0))) ?? 0,
            alerts: (try? value(system, kAudioHardwarePropertyDefaultSystemOutputDevice, initial: AudioObjectID(0))) ?? 0)
    }

    static func setDefaultDevice(_ id: AudioObjectID, role: SystemAudioRole) throws {
        guard try deviceState().choices(role).contains(where: { $0.id == id }) else {
            throw AudioFailure(message: "That audio device is no longer available.")
        }
        var property = address(role.selector)
        var value = id
        try check(AudioObjectSetPropertyData(system, &property, 0, nil, UInt32(MemoryLayout.size(ofValue: value)), &value),
                  "Could not change \(role.rawValue.lowercased()) device")
    }

    // Expose only a writable master control. HDMI/USB devices without one retain
    // their own hardware controls; app gain still works independently.
    private static func volumeProperty(_ id: AudioObjectID, scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress? {
        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyVolumeScalar] {
            var property = address(selector, scope: scope)
            var writable: DarwinBoolean = false
            if AudioObjectHasProperty(id, &property),
               AudioObjectIsPropertySettable(id, &property, &writable) == noErr, writable.boolValue { return property }
        }
        return nil
    }

    static func volume(_ id: AudioObjectID, scope: AudioObjectPropertyScope) -> Float? {
        guard var property = volumeProperty(id, scope: scope) else { return nil }
        var value: Float = 0
        var size = UInt32(MemoryLayout<Float>.size)
        guard AudioObjectGetPropertyData(id, &property, 0, nil, &size, &value) == noErr, value.isFinite else { return nil }
        return min(1, max(0, value))
    }

    static func setVolume(_ value: Float, id: AudioObjectID, scope: AudioObjectPropertyScope) throws {
        guard value.isFinite, var property = volumeProperty(id, scope: scope) else {
            throw AudioFailure(message: "Use this device’s hardware volume control.")
        }
        var level = min(1, max(0, value))
        try check(AudioObjectSetPropertyData(id, &property, 0, nil, UInt32(MemoryLayout<Float>.size), &level), "Could not change device volume")
    }
}

/// Event driven even while bypassed: no device polling timer or audio engine.
final class AudioDeviceObservation {
    private var registrations: [(AudioObjectID, AudioObjectPropertyAddress)] = []
    private let listener: AudioObjectPropertyListenerBlock
    init(devices: [AudioObjectID], changed: @escaping () -> Void) {
        listener = { _, _ in changed() }
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice,
                         kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice] {
            add(Hardware.system, Hardware.address(selector))
        }
        for id in devices {
            for selector in [kAudioDevicePropertyNominalSampleRate, kAudioDevicePropertyDeviceIsAlive,
                             kAudioDevicePropertyVolumeScalar, kAudioHardwareServiceDeviceProperty_VirtualMainVolume] {
                add(id, Hardware.address(selector, scope: kAudioObjectPropertyScopeWildcard, element: kAudioObjectPropertyElementWildcard))
            }
        }
    }
    private func add(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) {
        var property = address
        if AudioObjectAddPropertyListenerBlock(id, &property, .main, listener) == noErr { registrations.append((id, address)) }
    }
    deinit {
        for (id, address) in registrations {
            var property = address
            AudioObjectRemovePropertyListenerBlock(id, &property, .main, listener)
        }
    }
}

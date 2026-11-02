import AppKit
import CoreAudio
import Darwin

struct AudioFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

enum Hardware {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func check(_ status: OSStatus, _ action: String) throws {
        guard status == noErr else { throw AudioFailure(message: "\(action) (Core Audio \(status)).") }
    }

    static func address(_ selector: AudioObjectPropertySelector,
                        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    static func value<T>(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector, initial: T,
                         scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) throws -> T {
        var property = address(selector, scope: scope)
        var result = initial
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutablePointer(to: &result) {
            AudioObjectGetPropertyData(id, &property, 0, nil, &size, $0)
        }
        try check(status, "Could not read audio device")
        return result
    }

    static func objects(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) throws -> [AudioObjectID] {
        var property = address(selector)
        var size: UInt32 = 0
        try check(AudioObjectGetPropertyDataSize(id, &property, 0, nil, &size), "Could not find audio apps")
        guard size > 0 else { return [] }
        var result = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        try check(AudioObjectGetPropertyData(id, &property, 0, nil, &size, &result), "Could not list audio apps")
        return result
    }

    static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) throws -> String {
        var property = address(selector)
        var result: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        try check(AudioObjectGetPropertyData(id, &property, 0, nil, &size, &result), "Could not read audio name")
        return result?.takeRetainedValue() as String? ?? ""
    }

    static func defaultOutput() throws -> AudioObjectID {
        try value(system, kAudioHardwarePropertyDefaultOutputDevice, initial: AudioObjectID(0))
    }

    static func outerApplicationURL(_ url: URL) -> URL? {
        var path = ""
        for component in url.standardizedFileURL.pathComponents {
            path = (path as NSString).appendingPathComponent(component)
            if component.hasSuffix(".app") { return URL(fileURLWithPath: path) }
        }
        return nil
    }

    static func applications() -> [AudioApplication] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let openApps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated && $0.processIdentifier != ownPID
        }
        var groups: [String: AudioApplication] = [:]
        var ownerByPath: [String: String] = [:]
        var ownerByPID: [pid_t: String] = [:]
        for app in openApps {
            let key = app.bundleIdentifier ?? app.bundleURL?.path ?? "pid:\(app.processIdentifier)"
            ownerByPID[app.processIdentifier] = key
            if let url = app.bundleURL { ownerByPath[url.standardizedFileURL.path] = key }
            groups[key] = AudioApplication(id: key, name: app.localizedName ?? "App", icon: app.icon, processes: [])
        }
        // Application inventory is independent of audio-session availability or playback.
        let objects = (try? objects(system, kAudioHardwarePropertyProcessObjectList)) ?? []
        for object in objects {
            guard let pid = try? value(object, kAudioProcessPropertyPID, initial: pid_t(0)),
                  pid != ownPID else { continue }
            let active = (try? value(object, kAudioProcessPropertyIsRunningOutput, initial: UInt32(0))) == 1
            let running = NSRunningApplication(processIdentifier: pid)
            var pathBytes = [CChar](repeating: 0, count: 4096)
            proc_pidpath(pid, &pathBytes, UInt32(pathBytes.count))
            let path = String(cString: pathBytes)
            let outerPath = outerApplicationURL(URL(fileURLWithPath: path))?.path
            let bundleID = (try? string(object, kAudioProcessPropertyBundleID)) ?? ""
            let owner = ownerByPID[pid] ?? outerPath.flatMap { ownerByPath[$0] }
                ?? (groups[bundleID] == nil ? nil : bundleID)
            if let owner {
                let wasPlaying = groups[owner]?.isPlaying ?? false
                groups[owner]?.processes.append(object)
                groups[owner]?.isPlaying = wasPlaying || active
                continue
            }
            // Include audible background utilities too, without filling the list with system services.
            guard active, outerPath != nil else { continue }
            var processName = [CChar](repeating: 0, count: 1024)
            proc_name(pid, &processName, UInt32(processName.count))
            let fallbackName = String(cString: processName)
            let key = running?.bundleIdentifier ?? (bundleID.isEmpty ? "process:\(fallbackName):\(pid)" : bundleID)
            if groups[key] != nil {
                groups[key]?.processes.append(object)
            } else {
                groups[key] = AudioApplication(id: key, name: running?.localizedName ?? (fallbackName.isEmpty ? "App \(pid)" : fallbackName),
                                               icon: running?.icon, processes: [object], isPlaying: active)
            }
        }
        return groups.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

import AppKit
import CoreAudio

struct AudioApplication: Identifiable {
    let id: String
    let name: String
    let icon: NSImage?
    var processes: [AudioObjectID]
    var isPlaying = false
}

struct AppSoundSettings: Codable {
    // UIDs survive device reconnection; Core Audio object IDs do not.
    var outputDeviceUID: String?
    var outputDeviceName: String?
    var volume: Double = 1
    // Fraction of normal volume when another application is frontmost.
    var backgroundVolume: Double?
    var muted = false
    var balance: Double = 0
    var bands = [Double](repeating: 0, count: 10)

    var validated: Self {
        var result = self
        result.volume = volume.isFinite ? min(2, max(0, volume)) : 1
        result.backgroundVolume = backgroundVolume.flatMap { $0.isFinite ? min(1, max(0, $0)) : nil }
        result.balance = balance.isFinite ? min(1, max(-1, balance)) : 0
        result.bands = (0..<10).map { index in
            let value = bands.indices.contains(index) ? bands[index] : 0
            return value.isFinite ? min(12, max(-12, value)) : 0
        }
        return result
    }
}

enum SoundPreset: String, CaseIterable, Identifiable {
    case flat = "Flat", bass = "Bass boost", voice = "Voice clarity", night = "Night listening"
    var id: String { rawValue }
    var bands: [Double] {
        switch self {
        case .flat: return Array(repeating: 0, count: 10)
        case .bass: return [5, 5, 4, 2, 0, 0, 0, -1, -1, 0]
        case .voice: return [-4, -3, -2, -1, 0, 2, 4, 3, 1, 0]
        case .night: return [-4, -3, -2, 0, 1, 2, 2, 1, -1, -2]
        }
    }
}


struct SavedSoundPreset: Codable, Identifiable {
    let id: UUID
    let name: String
    let bands: [Double]
}

enum PresetSaveError: LocalizedError {
    case invalidName, duplicateName, invalidBands
    var errorDescription: String? {
        switch self {
        case .invalidName: return "Enter a name of 1–64 characters."
        case .duplicateName: return "A preset with this name already exists."
        case .invalidBands: return "The equalizer must have ten valid bands."
        }
    }
}

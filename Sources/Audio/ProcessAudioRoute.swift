import AVFoundation
import CoreAudio

@MainActor
protocol AppAudioRouting: AnyObject {
    var processes: [AudioObjectID] { get }
    var peak: Float { get }
    var onInterruption: (() -> Void)? { get set }
    func start(processes: [AudioObjectID], settings: AppSoundSettings, outputDeviceID: AudioObjectID) async throws
    func apply(_ settings: AppSoundSettings)
    func stop()
}

/// One explicitly selected app -> private process tap -> bounded stereo pipe -> output engine.
/// All hardware lifecycle changes happen on the main actor; callbacks only touch the C pipe.
@MainActor
final class ProcessAudioRoute: AppAudioRouting {
    private var tapID: AudioObjectID = 0
    private var aggregateID: AudioObjectID = 0
    private var ioProc: AudioDeviceIOProcID?
    private var pipe: OpaquePointer?
    private var engine: AVAudioEngine?
    private var description: CATapDescription?
    private var configurationObserver: NSObjectProtocol?
    var onInterruption: (() -> Void)?
    private(set) var processes: [AudioObjectID] = []
    private(set) var isActive = false

    var peak: Float { pipe.map(msm_peak) ?? 0 }

    func start(processes: [AudioObjectID], settings: AppSoundSettings, outputDeviceID: AudioObjectID) async throws {
        stop()
        self.processes = processes
        do {
            let description = CATapDescription(stereoMixdownOfProcesses: processes)
            description.name = "Mac Sound Manager"
            description.isPrivate = true
            // Permission denial or silent capture must never mute the original sound.
            description.muteBehavior = .unmuted
            self.description = description
            try Hardware.check(AudioHardwareCreateProcessTap(description, &tapID), "Could not access app audio")
            let format = try Hardware.value(tapID, kAudioTapPropertyFormat, initial: AudioStreamBasicDescription())
            guard format.mFormatID == kAudioFormatLinearPCM,
                  format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
                  format.mBitsPerChannel == 32, format.mChannelsPerFrame == 2,
                  let audioFormat = AVAudioFormat(standardFormatWithSampleRate: format.mSampleRate, channels: 2),
                  let pipe = msm_create(format.mSampleRate) else {
                throw AudioFailure(message: "This app’s audio format is not supported yet. Use a stereo output device.")
            }
            self.pipe = pipe
            apply(settings)
            let aggregate: [String: Any] = [
                kAudioAggregateDeviceNameKey: "Mac Sound Manager capture",
                kAudioAggregateDeviceUIDKey: UUID().uuidString,
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceTapAutoStartKey: false,
                kAudioAggregateDeviceTapListKey: [[
                    kAudioSubTapUIDKey: description.uuid.uuidString,
                    kAudioSubTapDriftCompensationKey: true
                ]]
            ]
            try Hardware.check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID), "Could not prepare audio capture")
            let captureRate = try Hardware.value(aggregateID, kAudioDevicePropertyNominalSampleRate, initial: Double(0))
            guard abs(captureRate - format.mSampleRate) < 1 else {
                throw AudioFailure(message: "This output’s capture sample rate is not supported yet. Try a different output device.")
            }
            try Hardware.check(AudioDeviceCreateIOProcIDWithBlock(&ioProc, aggregateID, nil) { _, input, _, _, _ in
                let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
                if buffers.count == 1, let buffer = buffers.first, let data = buffer.mData, buffer.mNumberChannels == 2 {
                    let samples = data.assumingMemoryBound(to: Float.self)
                    msm_push(pipe, samples, samples.advanced(by: 1), buffer.mDataByteSize / 8, 2)
                } else if buffers.count == 2, buffers[0].mNumberChannels == 1, buffers[1].mNumberChannels == 1,
                          let left = buffers[0].mData, let right = buffers[1].mData {
                    msm_push(pipe, left.assumingMemoryBound(to: Float.self), right.assumingMemoryBound(to: Float.self),
                             min(buffers[0].mDataByteSize, buffers[1].mDataByteSize) / 4, 1)
                }
            }, "Could not create audio callback")

            let engine = AVAudioEngine()
            self.engine = engine
            guard let outputUnit = engine.outputNode.audioUnit, outputDeviceID != 0 else {
                throw AudioFailure(message: "The selected output device is unavailable.")
            }
            var selectedDevice = outputDeviceID
            try Hardware.check(AudioUnitSetProperty(outputUnit, kAudioOutputUnitProperty_CurrentDevice,
                kAudioUnitScope_Global, 0, &selectedDevice, UInt32(MemoryLayout<AudioObjectID>.size)),
                "Could not select the app’s output device")
            let outputFormat = engine.outputNode.inputFormat(forBus: 0)
            guard outputFormat.sampleRate > 0, outputFormat.channelCount > 0 else {
                throw AudioFailure(message: "The selected device has no usable audio output.")
            }
            let source = AVAudioSourceNode(format: audioFormat) { _, _, frames, output -> OSStatus in
                let buffers = UnsafeMutableAudioBufferListPointer(output)
                for buffer in buffers { if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) } }
                guard buffers.count == 2, let left = buffers[0].mData, let right = buffers[1].mData else { return noErr }
                msm_render(pipe, left.assumingMemoryBound(to: Float.self), right.assumingMemoryBound(to: Float.self), frames, 1)
                return noErr
            }
            engine.attach(source)
            engine.connect(source, to: engine.mainMixerNode, format: audioFormat)
            engine.connect(engine.mainMixerNode, to: engine.outputNode, format: outputFormat)
            engine.prepare()
            try engine.start()
            try Hardware.check(AudioDeviceStart(aggregateID, ioProc), "Could not start audio capture")

            configurationObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange,
                object: engine, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.engine === engine else { return }
                    self.stop()
                    self.onInterruption?()
                }
            }

            // Preflight with original audio untouched, until permission and a real signal are confirmed.
            while true {
                try Task.checkCancellation()
                guard self.pipe == pipe else { throw CancellationError() }
                if msm_has_signal(pipe) {
                    description.muteBehavior = .mutedWhenTapped
                    var property = Hardware.address(kAudioTapPropertyDescription)
                    var updated = Unmanaged.passUnretained(description).toOpaque()
                    try Hardware.check(AudioObjectSetPropertyData(tapID, &property, 0, nil,
                        UInt32(MemoryLayout<UnsafeMutableRawPointer>.size), &updated), "Could not route app audio")
                    msm_set_playback(pipe, true)
                    isActive = true
                    return
                }
                try await Task.sleep(for: .milliseconds(25))
            }
        } catch {
            stop()
            throw error
        }
    }

    func apply(_ settings: AppSoundSettings) {
        guard let pipe else { return }
        msm_set_gain(pipe, settings.muted ? 0 : Float(settings.volume))
        msm_set_balance(pipe, Float(settings.balance))
        for (index, gain) in settings.bands.enumerated() { msm_set_band(pipe, Int32(index), Float(gain)) }
    }

    func stop() {
        if let configurationObserver { NotificationCenter.default.removeObserver(configurationObserver) }
        configurationObserver = nil
        // Stop reading first: mutedWhenTapped restores original audio automatically.
        if aggregateID != 0, let ioProc {
            AudioDeviceStop(aggregateID, ioProc)
            AudioDeviceDestroyIOProcID(aggregateID, ioProc)
        }
        ioProc = nil
        engine?.stop()
        engine = nil
        if aggregateID != 0 { AudioHardwareDestroyAggregateDevice(aggregateID) }
        if tapID != 0 { AudioHardwareDestroyProcessTap(tapID) }
        aggregateID = 0
        tapID = 0
        description = nil
        if let pipe { msm_destroy(pipe) }
        pipe = nil
        isActive = false
    }
}

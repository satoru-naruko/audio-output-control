import CoreAudio
import Foundation

/// Redirects one app's audio to a chosen output device with a gain:
///
///   app processes --(process tap, original output muted)--> private aggregate
///   device [tap as input, target device as output] --(IOProc: copy * gain)--> speakers
///
/// This is how per-app routing and per-app volume work on macOS, which has no
/// public equivalent of Windows' per-app endpoint / ISimpleAudioVolume.
/// Taps only live as long as this process; when the app quits, audio returns
/// to normal automatically.
final class ProcessTapRoute {
    let processObjectIDs: [AudioObjectID]
    let outputUID: String

    private var tapID = AudioObject.unknown
    private var aggregateID = AudioObject.unknown
    private var ioProcID: AudioDeviceIOProcID?
    private let gainPointer: UnsafeMutablePointer<Float32>
    private let queue = DispatchQueue(label: "AudioOutputControl.route", qos: .userInteractive)

    /// Linear gain applied in the IOProc (read on the audio thread).
    var gain: Float {
        get { gainPointer.pointee }
        set { gainPointer.pointee = newValue }
    }

    init(processObjectIDs: [AudioObjectID], output: OutputDevice, gain: Float) throws {
        self.processObjectIDs = processObjectIDs
        self.outputUID = output.uid
        gainPointer = UnsafeMutablePointer<Float32>.allocate(capacity: 1)
        gainPointer.initialize(to: gain)
        do {
            try start(output: output)
        } catch {
            teardown()
            throw error
        }
    }

    deinit {
        teardown()
        gainPointer.deallocate()
    }

    private func start(output: OutputDevice) throws {
        let description = CATapDescription(stereoMixdownOfProcesses: processObjectIDs)
        description.uuid = UUID()
        description.muteBehavior = .mutedWhenTapped

        var tap = AudioObject.unknown
        try CoreAudioError.check(AudioHardwareCreateProcessTap(description, &tap), "Creating the process tap")
        tapID = tap

        let tapFormat = AudioObject.get(tapID, kAudioTapPropertyFormat, initial: AudioStreamBasicDescription())
        let tapChannels = Int(max(1, tapFormat?.mChannelsPerFrame ?? 2))

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "AudioOutputControl Route",
            kAudioAggregateDeviceUIDKey: OutputDevices.privateUIDPrefix + UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: output.uid,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [
                [kAudioSubDeviceUIDKey: output.uid],
            ],
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapDriftCompensationKey: true,
                    kAudioSubTapUIDKey: description.uuid.uuidString,
                ],
            ],
        ]
        var device = AudioObject.unknown
        try CoreAudioError.check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device),
                                 "Creating the routing device")
        aggregateID = device

        let stereo = OutputDevices.stereoChannels(output.id)
        let gain = gainPointer
        var procID: AudioDeviceIOProcID?
        try CoreAudioError.check(
            AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, queue) { _, inputData, _, outputData, _ in
                TapRenderer.render(input: inputData, output: outputData, tapChannels: tapChannels,
                                   left: stereo.left, right: stereo.right, gain: gain.pointee)
            },
            "Creating the audio callback")
        ioProcID = procID
        disableSubDeviceInputs()

        try CoreAudioError.check(AudioDeviceStart(aggregateID, procID), "Starting the routing device")
    }

    /// The aggregate exposes the output device's own input streams too (e.g. a
    /// headset mic). Only the tap stream (listed last) is needed; leaving the
    /// others on would open the microphone (mic indicator / mic permission prompt).
    private func disableSubDeviceInputs() {
        guard let procID = ioProcID else { return }
        let streamCount = AudioObject.getArray(aggregateID, kAudioDevicePropertyStreams,
                                               scope: kAudioObjectPropertyScopeInput,
                                               initial: AudioStreamID(0)).count
        guard streamCount > 1,
              let flagsOffset = MemoryLayout<AudioHardwareIOProcStreamUsage>.offset(of: \.mStreamIsOn) else { return }

        let byteCount = flagsOffset + MemoryLayout<UInt32>.stride * streamCount
        let raw = UnsafeMutableRawPointer.allocate(byteCount: byteCount,
                                                   alignment: MemoryLayout<AudioHardwareIOProcStreamUsage>.alignment)
        defer { raw.deallocate() }
        raw.initializeMemory(as: UInt8.self, repeating: 0, count: byteCount)
        let usage = raw.bindMemory(to: AudioHardwareIOProcStreamUsage.self, capacity: 1)
        usage.pointee.mIOProc = unsafeBitCast(procID, to: UnsafeMutableRawPointer.self)
        usage.pointee.mNumberStreams = UInt32(streamCount)

        var address = AudioObject.address(kAudioDevicePropertyIOProcStreamUsage, kAudioObjectPropertyScopeInput)
        var size = UInt32(byteCount)
        guard AudioObjectGetPropertyData(aggregateID, &address, 0, nil, &size, raw) == noErr else { return }
        let flags = (raw + flagsOffset).assumingMemoryBound(to: UInt32.self)
        for index in 0..<(streamCount - 1) {
            flags[index] = 0
        }
        flags[streamCount - 1] = 1
        let status = AudioObjectSetPropertyData(aggregateID, &address, 0, nil, size, raw)
        if status != noErr {
            NSLog("AudioOutputControl: could not disable sub-device inputs (OSStatus \(status))")
        }
    }

    private func teardown() {
        if let procID = ioProcID {
            AudioDeviceStop(aggregateID, procID)
            AudioDeviceDestroyIOProcID(aggregateID, procID)
            ioProcID = nil
        }
        if aggregateID != AudioObject.unknown {
            AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = AudioObject.unknown
        }
        if tapID != AudioObject.unknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObject.unknown
        }
    }
}

/// Real-time copy from the tap's input stream to the device's output streams.
/// No allocation or locking: runs on the HAL IO thread.
enum TapRenderer {
    static func render(input: UnsafePointer<AudioBufferList>,
                       output: UnsafeMutablePointer<AudioBufferList>,
                       tapChannels: Int, left: Int, right: Int, gain: Float32) {
        let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outputs = UnsafeMutableAudioBufferListPointer(output)

        var inputTotal = 0
        for buffer in inputs { inputTotal += Int(buffer.mNumberChannels) }
        var outputTotal = 0
        for buffer in outputs { outputTotal += Int(buffer.mNumberChannels) }

        // Aggregate inputs list sub-device inputs (e.g. a headset mic) first and
        // the tap's channels last.
        let tapBase = max(0, inputTotal - tapChannels)
        let sampleSize = MemoryLayout<Float32>.size

        var outputBase = 0
        for buffer in outputs {
            let channels = Int(buffer.mNumberChannels)
            defer { outputBase += channels }
            guard channels > 0, let out = buffer.mData?.assumingMemoryBound(to: Float32.self) else { continue }
            let outFrames = Int(buffer.mDataByteSize) / (sampleSize * channels)

            for channel in 0..<channels {
                let outChannel = outputBase + channel
                // Stereo tap -> the device's preferred L/R pair; mono devices get L.
                var tapChannel = -1
                if outputTotal == 1 {
                    tapChannel = 0
                } else if outChannel == left {
                    tapChannel = 0
                } else if outChannel == right {
                    tapChannel = min(1, tapChannels - 1)
                }

                var source: UnsafeMutablePointer<Float32>?
                var sourceStride = 1
                var sourceFrames = 0
                if tapChannel >= 0 {
                    let inChannel = tapBase + tapChannel
                    var base = 0
                    for inBuffer in inputs {
                        let inChannels = Int(inBuffer.mNumberChannels)
                        if inChannels > 0, inChannel < base + inChannels,
                           let data = inBuffer.mData?.assumingMemoryBound(to: Float32.self) {
                            source = data + (inChannel - base)
                            sourceStride = inChannels
                            sourceFrames = Int(inBuffer.mDataByteSize) / (sampleSize * inChannels)
                            break
                        }
                        base += inChannels
                    }
                }

                var frame = 0
                if let source {
                    let count = min(outFrames, sourceFrames)
                    while frame < count {
                        out[frame * channels + channel] = source[frame * sourceStride] * gain
                        frame += 1
                    }
                }
                while frame < outFrames {
                    out[frame * channels + channel] = 0
                    frame += 1
                }
            }
        }
    }
}

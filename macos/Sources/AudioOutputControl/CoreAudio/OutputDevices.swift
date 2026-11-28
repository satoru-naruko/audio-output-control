import CoreAudio
import Foundation

struct OutputDevice: Identifiable, Hashable {
    let id: AudioDeviceID
    let uid: String
    let name: String
}

/// System output devices: enumeration, default device and master volume.
/// Everything here is public Core Audio API and works without the GUI running.
enum OutputDevices {
    /// UID prefix of the private aggregate devices this app creates for routing.
    static let privateUIDPrefix = "io.github.satoru-naruko.AudioOutputControl.route."

    static func all() -> [OutputDevice] {
        let ids = AudioObject.getArray(AudioObject.system, kAudioHardwarePropertyDevices, initial: AudioDeviceID(0))
        return ids.compactMap { id -> OutputDevice? in
            guard hasOutput(id),
                  let uid = AudioObject.getString(id, kAudioDevicePropertyDeviceUID),
                  !uid.hasPrefix(privateUIDPrefix),
                  !uid.hasPrefix("CADefaultDeviceAggregate") else { return nil }
            // Hide devices that can never be an output target (e.g. private helpers).
            if let canBeDefault = AudioObject.get(id, kAudioDevicePropertyDeviceCanBeDefaultDevice,
                                                  scope: kAudioObjectPropertyScopeOutput, initial: UInt32(1)),
               canBeDefault == 0 {
                return nil
            }
            let name = AudioObject.getString(id, kAudioObjectPropertyName) ?? uid
            return OutputDevice(id: id, uid: uid, name: name)
        }
    }

    static func hasOutput(_ id: AudioDeviceID) -> Bool {
        !AudioObject.getArray(id, kAudioDevicePropertyStreams,
                              scope: kAudioObjectPropertyScopeOutput, initial: AudioStreamID(0)).isEmpty
    }

    static func defaultOutputID() -> AudioDeviceID? {
        guard let id = AudioObject.get(AudioObject.system, kAudioHardwarePropertyDefaultOutputDevice,
                                       initial: AudioDeviceID(0)),
              id != AudioObject.unknown else { return nil }
        return id
    }

    static func defaultOutputUID() -> String? {
        defaultOutputID().flatMap { AudioObject.getString($0, kAudioDevicePropertyDeviceUID) }
    }

    static func setDefault(_ id: AudioDeviceID) throws {
        try CoreAudioError.check(
            AudioObject.set(AudioObject.system, kAudioHardwarePropertyDefaultOutputDevice, value: id),
            "Setting the default output device")
    }

    /// Zero-based channel indices the device prefers for stereo L/R.
    static func stereoChannels(_ id: AudioDeviceID) -> (left: Int, right: Int) {
        let channels = AudioObject.getArray(id, kAudioDevicePropertyPreferredChannelsForStereo,
                                            scope: kAudioObjectPropertyScopeOutput, initial: UInt32(0))
        if channels.count == 2, channels[0] >= 1, channels[1] >= 1 {
            return (Int(channels[0]) - 1, Int(channels[1]) - 1)
        }
        return (0, 1)
    }

    // MARK: - Volume / mute

    /// Device output volume 0...1, nil if the device has no volume control (e.g. HDMI).
    static func volume(_ id: AudioDeviceID) -> Float? {
        if let main = AudioObject.get(id, kAudioDevicePropertyVolumeScalar, scope: kAudioObjectPropertyScopeOutput,
                                      element: kAudioObjectPropertyElementMain, initial: Float32(0)) {
            return main
        }
        let (left, right) = stereoChannels(id)
        let values = [left, right].compactMap { channel in
            AudioObject.get(id, kAudioDevicePropertyVolumeScalar, scope: kAudioObjectPropertyScopeOutput,
                            element: AudioObjectPropertyElement(channel + 1), initial: Float32(0))
        }
        return values.isEmpty ? nil : values.reduce(0, +) / Float(values.count)
    }

    static func setVolume(_ id: AudioDeviceID, _ volume: Float) throws {
        let value = Float32(min(max(volume, 0), 1))
        let output = kAudioObjectPropertyScopeOutput
        if AudioObject.isSettable(id, kAudioDevicePropertyVolumeScalar, scope: output,
                                  element: kAudioObjectPropertyElementMain) {
            try CoreAudioError.check(
                AudioObject.set(id, kAudioDevicePropertyVolumeScalar, scope: output,
                                element: kAudioObjectPropertyElementMain, value: value),
                "Setting the device volume")
            return
        }
        let (left, right) = stereoChannels(id)
        var changed = false
        for channel in Set([left, right]) {
            let element = AudioObjectPropertyElement(channel + 1)
            if AudioObject.isSettable(id, kAudioDevicePropertyVolumeScalar, scope: output, element: element) {
                try CoreAudioError.check(
                    AudioObject.set(id, kAudioDevicePropertyVolumeScalar, scope: output, element: element, value: value),
                    "Setting the device volume")
                changed = true
            }
        }
        if !changed {
            throw CLIError("this output device has no software volume control")
        }
    }

    static func isMuted(_ id: AudioDeviceID) -> Bool? {
        AudioObject.get(id, kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput,
                        initial: UInt32(0)).map { $0 != 0 }
    }

    static func setMuted(_ id: AudioDeviceID, _ muted: Bool) throws {
        try CoreAudioError.check(
            AudioObject.set(id, kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput,
                            value: UInt32(muted ? 1 : 0)),
            "Muting the device")
    }

    // MARK: - Lookup

    /// Exact (case-insensitive) name match first, then substring match.
    static func find(_ query: String, in devices: [OutputDevice]) throws -> (device: OutputDevice, note: String?) {
        if let exact = devices.first(where: { $0.name.caseInsensitiveCompare(query) == .orderedSame }) {
            return (exact, nil)
        }
        let matches = devices.filter { $0.name.range(of: query, options: .caseInsensitive) != nil }
        guard let first = matches.first else {
            throw CLIError("no output device matches '\(query)'. Available: "
                + devices.map(\.name).joined(separator: ", "))
        }
        let note = matches.count > 1
            ? "note: multiple matches (\(matches.map(\.name).joined(separator: ", "))), using '\(first.name)'"
            : nil
        return (first, note)
    }
}

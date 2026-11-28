import Foundation

/// Per-app routing/volume rule. Unlike Windows, macOS does not remember these
/// itself, so they are persisted here and re-applied whenever the app shows up.
struct AppRule: Codable, Equatable {
    /// Target output device UID; nil = follow the system default device.
    var deviceUID: String?
    var volume: Float = 1
    var muted = false

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        deviceUID = try container.decodeIfPresent(String.self, forKey: .deviceUID)
        volume = try container.decodeIfPresent(Float.self, forKey: .volume) ?? 1
        muted = try container.decodeIfPresent(Bool.self, forKey: .muted) ?? false
    }

    /// A tap is only created for apps that are actually changed.
    var needsRoute: Bool { deviceUID != nil || muted || volume < 0.995 }

    /// Slider position -> amplitude (squared for a more natural loudness curve).
    var gain: Float { muted ? 0 : volume * volume }
}

/// Persisted settings (~/Library/Application Support/AudioOutputControl/settings.json).
struct Settings: Codable {
    var widgetVisible = false
    /// Top-left corner of the widget in screen coordinates.
    var widgetX: Double?
    var widgetY: Double?
    var widgetTopmost = true
    var pinnedApps: [String] = []
    var appRules: [String: AppRule] = [:]

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        widgetVisible = try container.decodeIfPresent(Bool.self, forKey: .widgetVisible) ?? false
        widgetX = try container.decodeIfPresent(Double.self, forKey: .widgetX)
        widgetY = try container.decodeIfPresent(Double.self, forKey: .widgetY)
        widgetTopmost = try container.decodeIfPresent(Bool.self, forKey: .widgetTopmost) ?? true
        pinnedApps = try container.decodeIfPresent([String].self, forKey: .pinnedApps) ?? []
        appRules = try container.decodeIfPresent([String: AppRule].self, forKey: .appRules) ?? [:]
    }

    static var fileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AudioOutputControl", isDirectory: true)
            .appendingPathComponent("settings.json")
    }

    static func load() -> Settings {
        guard let data = try? Data(contentsOf: fileURL),
              let settings = try? JSONDecoder().decode(Settings.self, from: data) else {
            return Settings()
        }
        return settings
    }

    func save() {
        do {
            let url = Settings.fileURL
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(self).write(to: url, options: .atomic)
        } catch {
            // Settings are best-effort; never crash over them.
            NSLog("AudioOutputControl: failed to save settings: \(error)")
        }
    }
}

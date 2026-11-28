import Foundation

/// "Start at login (widget mode)" via a per-user LaunchAgent — the same file
/// the installer's optional component writes.
enum LoginItem {
    static let label = "io.github.satoru-naruko.AudioOutputControl"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
            .appendingPathComponent("\(label).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func setEnabled(_ enabled: Bool) throws {
        let url = plistURL
        guard enabled else {
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
            return
        }
        let executable = Bundle.main.executablePath
            ?? "/Applications/AudioOutputControl.app/Contents/MacOS/AudioOutputControl"
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [executable, "--widget"],
            "RunAtLoad": true,
            "ProcessType": "Interactive",
            "LimitLoadToSessionType": "Aqua",
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}

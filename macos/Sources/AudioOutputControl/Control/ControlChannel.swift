import AppKit
import CoreFoundation

/// Output of one CLI command, also the wire format between the CLI and the app.
struct CommandResult: Codable {
    var code: Int32 = 0
    var out = ""
    var err = ""

    mutating func line(_ text: String) { out += text + "\n" }
    mutating func errorLine(_ text: String) { err += text + "\n" }
}

/// Request/response IPC between the CLI process and the running app, over a
/// CFMessagePort. Per-app routing lives in the app process (process taps die
/// with the process that created them), so app commands are executed there.
enum ControlChannel {
    static let portName = "io.github.satoru-naruko.AudioOutputControl.control"

    @MainActor static var handler: (@MainActor ([String]) -> CommandResult)?
    private static var localPort: CFMessagePort?

    /// Starts listening on the main run loop. Returns false if another instance owns the port.
    @MainActor
    @discardableResult
    static func startServer() -> Bool {
        guard localPort == nil else { return true }
        var shouldFree: DarwinBoolean = false
        let callback: CFMessagePortCallBack = { _, _, data, _ in
            let request = data.map { $0 as Data } ?? Data()
            let reply: Data = MainActor.assumeIsolated {
                ControlChannel.handle(request)
            }
            return Unmanaged.passRetained(reply as CFData)
        }
        guard let port = CFMessagePortCreateLocal(nil, portName as CFString, callback, nil, &shouldFree) else {
            return false
        }
        let source = CFMessagePortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        localPort = port
        return true
    }

    @MainActor
    private static func handle(_ request: Data) -> Data {
        var result: CommandResult
        if let args = try? JSONDecoder().decode([String].self, from: request), let handler {
            result = handler(args)
        } else {
            result = CommandResult(code: 1, out: "", err: "error: invalid request\n")
        }
        return (try? JSONEncoder().encode(result)) ?? Data()
    }

    /// True if a running app owns the control port (even if it is busy).
    static var isAppRunning: Bool {
        guard let remote = CFMessagePortCreateRemote(nil, portName as CFString) else { return false }
        CFMessagePortInvalidate(remote)
        return true
    }

    /// Sends a command to the running app. nil if the app is not running or did not answer.
    static func send(_ args: [String], timeout: CFTimeInterval = 15) -> CommandResult? {
        guard let remote = CFMessagePortCreateRemote(nil, portName as CFString),
              let payload = try? JSONEncoder().encode(args) else { return nil }
        defer { CFMessagePortInvalidate(remote) }
        var reply: Unmanaged<CFData>?
        let status = CFMessagePortSendRequest(remote, 0, payload as CFData, 2, timeout,
                                              CFRunLoopMode.defaultMode.rawValue, &reply)
        guard status == 0, let reply else { return nil }
        let data = reply.takeRetainedValue() as Data
        return try? JSONDecoder().decode(CommandResult.self, from: data)
    }
}

/// Locates and launches the app bundle from the CLI.
enum AppLauncher {
    static var bundlePath: String {
        if let executable = Bundle.main.executableURL?.resolvingSymlinksInPath().path,
           let range = executable.range(of: ".app/Contents/MacOS/") {
            return String(executable[..<range.lowerBound]) + ".app"
        }
        return "/Applications/AudioOutputControl.app"
    }

    /// Starts the app in the background (menu bar only, no main window).
    static func launchInBackground() -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-g", "-j", "-a", bundlePath, "--args", "--background"]
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }
}

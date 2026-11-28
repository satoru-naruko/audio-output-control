import Foundation

/// The CLI commands (same set and output style as the Windows build).
/// App commands need the running app's AudioController; device commands work anywhere.
@MainActor
enum CommandProcessor {
    static let appCommands: Set<String> = [
        "list", "set-volume", "mute", "unmute", "toggle-mute", "set-device", "cycle-device",
    ]
    static let deviceCommands: Set<String> = ["devices", "set-default-device", "set-master-volume"]
    static let helpCommands: Set<String> = ["help", "-h", "--help"]

    static func isCommand(_ argument: String) -> Bool {
        let command = argument.lowercased()
        return appCommands.contains(command) || deviceCommands.contains(command) || helpCommands.contains(command)
    }

    /// GUI launches only pass flags (--widget, --background, -psn_..., -NS...);
    /// anything else is a CLI invocation (unknown words print an error + help).
    static func isCLIInvocation(_ firstArgument: String) -> Bool {
        !firstArgument.hasPrefix("-") || helpCommands.contains(firstArgument.lowercased())
    }

    static let helpText = """
        AudioOutputControl CLI (Stream Deck friendly)

        usage:
          audio-output-control list                         list audio apps (volume/mute/device)
          audio-output-control devices                      list output devices (* = default)
          audio-output-control set-volume <app> <v>         v = 0-100, +n or -n (relative)
          audio-output-control mute|unmute|toggle-mute <app>
          audio-output-control set-device <app> <device>    route app to device (name substring)
          audio-output-control set-device <app> default     reset app to system default device
          audio-output-control cycle-device <app>           cycle app: default -> dev1 -> dev2 -> ...
          audio-output-control set-default-device <device>  change the system default device
          audio-output-control set-master-volume <v>        default device volume, 0-100 / +n / -n

        <app> matches the app name, bundle id or executable name, case-insensitive substring
        (e.g. "chrome", "spotify", "com.apple.music").
        The same commands are available as URLs, e.g. audiooutputcontrol://toggle-mute/spotify

        """

    static func run(_ args: [String], controller: AudioController?) -> CommandResult {
        var result = CommandResult()
        do {
            try execute(args, controller, &result)
        } catch {
            result.code = 1
            result.errorLine("error: \(error)")
        }
        return result
    }

    private static func execute(_ args: [String], _ controller: AudioController?, _ r: inout CommandResult) throws {
        guard let first = args.first else {
            r.out += helpText
            return
        }
        let command = first.lowercased()
        if appCommands.contains(command) {
            guard let controller else { throw CLIError("internal error: '\(command)' needs the running app") }
            controller.refresh()
        }

        switch command {
        case "list":
            let ctl = controller!
            if ctl.apps.isEmpty { r.line("(no audio apps)") }
            for app in ctl.apps {
                let device = app.deviceUID.map { uid in
                    ctl.devices.first(where: { $0.uid == uid })?.name ?? uid
                } ?? "(default)"
                r.line(pad(app.name, 28)
                    + " vol=" + pad(String(percent(app.volume)), 3, alignRight: true) + "%"
                    + "  mute=" + pad(app.muted ? "yes" : "no", 5)
                    + " device=" + device
                    + "  playing=" + (app.isPlaying ? "yes" : "no")
                    + "  pids=[" + app.pids.map { String($0) }.joined(separator: ",") + "]")
            }

        case "devices":
            let defaultUID = OutputDevices.defaultOutputUID()
            for device in OutputDevices.all() {
                r.line("\(device.uid == defaultUID ? "*" : " ") \(device.name)")
            }

        case "set-volume":
            try require(args, 3, "set-volume <app> <0-100 | +n | -n>")
            let (app, note) = try controller!.findApp(args[1])
            if let note { r.errorLine(note) }
            let target = try resolveVolume(args[2], current: app.volume)
            controller!.setVolume(app.key, target)
            r.line("\(app.name): volume \(percent(target))%")

        case "mute", "unmute":
            try require(args, 2, "\(command) <app>")
            let (app, note) = try controller!.findApp(args[1])
            if let note { r.errorLine(note) }
            let mute = command == "mute"
            controller!.setMuted(app.key, mute)
            r.line("\(app.name): \(mute ? "muted" : "unmuted")")

        case "toggle-mute":
            try require(args, 2, "toggle-mute <app>")
            let (app, note) = try controller!.findApp(args[1])
            if let note { r.errorLine(note) }
            controller!.setMuted(app.key, !app.muted)
            r.line("\(app.name): \(app.muted ? "unmuted" : "muted")")

        case "set-device":
            try require(args, 3, "set-device <app> <device | default>")
            let (app, note) = try controller!.findApp(args[1])
            if let note { r.errorLine(note) }
            if args[2].caseInsensitiveCompare("default") == .orderedSame {
                controller!.setDevice(app.key, nil)
                r.line("\(app.name): device -> (system default)")
            } else {
                let (device, deviceNote) = try OutputDevices.find(args[2], in: controller!.devices)
                if let deviceNote { r.errorLine(deviceNote) }
                controller!.setDevice(app.key, device.uid)
                r.line("\(app.name): device -> \(device.name)")
            }

        case "cycle-device":
            try require(args, 2, "cycle-device <app>")
            let ctl = controller!
            let (app, note) = try ctl.findApp(args[1])
            if let note { r.errorLine(note) }
            // Cycle order: system default -> device 1 -> device 2 -> ... -> system default
            let order: [String?] = [nil] + ctl.devices.map { Optional($0.uid) }
            let index = order.firstIndex(where: { $0 == app.deviceUID }) ?? -1
            let next = order[(index + 1) % order.count]
            ctl.setDevice(app.key, next)
            let name = next.flatMap { uid in ctl.devices.first(where: { $0.uid == uid })?.name }
                ?? "(system default)"
            r.line("\(app.name): device -> \(name)")

        case "set-default-device":
            try require(args, 2, "set-default-device <device>")
            let (device, note) = try OutputDevices.find(args[1], in: OutputDevices.all())
            if let note { r.errorLine(note) }
            try OutputDevices.setDefault(device.id)
            controller?.refresh()
            r.line("default device -> \(device.name)")

        case "set-master-volume":
            try require(args, 2, "set-master-volume <0-100 | +n | -n>")
            guard let id = OutputDevices.defaultOutputID() else { throw CLIError("no default output device") }
            let target = try resolveVolume(args[1], current: OutputDevices.volume(id) ?? 0)
            try OutputDevices.setVolume(id, target)
            controller?.refresh()
            r.line("master: volume \(percent(target))%")

        case "help", "-h", "--help":
            r.out += helpText

        default:
            r.code = 1
            r.errorLine("unknown command: \(first)")
            r.out += helpText
        }
    }

    // MARK: - Helpers

    private static func require(_ args: [String], _ count: Int, _ usage: String) throws {
        if args.count < count {
            throw CLIError("usage: audio-output-control \(usage)")
        }
    }

    /// "50" -> 0.5, "+10"/"-10" relative to the current value (percent points).
    private static func resolveVolume(_ argument: String, current: Float) throws -> Float {
        let text = argument.trimmingCharacters(in: .whitespaces)
        let relative = text.hasPrefix("+") || text.hasPrefix("-")
        let numberText = text.hasPrefix("+") ? String(text.dropFirst()) : text
        guard let value = Float(numberText) else { throw CLIError("invalid volume: \(argument)") }
        let target = relative ? current * 100 + value : value
        return min(max(target, 0), 100) / 100
    }

    private static func percent(_ volume: Float) -> Int {
        Int((volume * 100).rounded())
    }

    private static func pad(_ text: String, _ width: Int, alignRight: Bool = false) -> String {
        guard text.count < width else { return text }
        let padding = String(repeating: " ", count: width - text.count)
        return alignRight ? padding + text : text + padding
    }
}

/// Runs in the short-lived CLI process: forwards to the app, launching it if needed.
@MainActor
enum CLIClient {
    static func run(_ args: [String]) -> Int32 {
        let command = args[0].lowercased()

        // help / unknown commands never need the app.
        guard CommandProcessor.isCommand(command), !CommandProcessor.helpCommands.contains(command) else {
            return emit(CommandProcessor.run(args, controller: nil))
        }

        if ControlChannel.isAppRunning {
            // Never relaunch + resend here: the app may already have executed the
            // command (a relative "+10" would then be applied twice).
            if let result = ControlChannel.send(args) {
                return emit(result)
            }
            fputs("error: Audio Output Control is running but did not respond\n", stderr)
            return 1
        }

        // App not running: device-level commands can be done right here.
        if CommandProcessor.deviceCommands.contains(command) {
            return emit(CommandProcessor.run(args, controller: nil))
        }

        guard AppLauncher.launchInBackground() else {
            fputs("error: could not launch \(AppLauncher.bundlePath)\n", stderr)
            return 1
        }
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            usleep(200_000)
            if let result = ControlChannel.send(args) {
                return emit(result)
            }
        }
        fputs("error: Audio Output Control did not respond\n", stderr)
        return 1
    }

    private static func emit(_ result: CommandResult) -> Int32 {
        if !result.out.isEmpty {
            FileHandle.standardOutput.write(Data(result.out.utf8))
        }
        if !result.err.isEmpty {
            FileHandle.standardError.write(Data(result.err.utf8))
        }
        return result.code
    }
}

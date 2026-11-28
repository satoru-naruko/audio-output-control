import AppKit

/// One executable for the GUI, the widget and the CLI (like the Windows exe):
///   no arguments      -> GUI (menu bar + main window)
///   --widget          -> GUI with only the widget (used by the login item)
///   --background      -> GUI, menu bar only (used when the CLI starts the app)
///   <command> ...     -> CLI (see `audio-output-control help`)
@main
@MainActor
enum Entry {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        if let first = args.first, CommandProcessor.isCLIInvocation(first) {
            exit(CLIClient.run(args))
        }

        let mode: LaunchMode
        if args.contains("--widget") {
            mode = .widget
        } else if args.contains("--background") {
            mode = .background
        } else {
            mode = .normal
        }

        // Single instance: hand over to the running copy and exit.
        let activation: String
        switch mode {
        case .normal: activation = "main"
        case .widget: activation = "widget"
        case .background: activation = "none"
        }
        if ControlChannel.isAppRunning {
            // Even if the running copy is too busy to answer, never start a second
            // instance: two apps would tap the same processes.
            _ = ControlChannel.send(["__activate", activation], timeout: 3)
            exit(0)
        }

        let app = NSApplication.shared
        let delegate = AppDelegate(mode: mode)
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}

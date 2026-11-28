import AppKit
import SwiftUI

enum LaunchMode {
    /// Plain launch (Finder, Launchpad, `open`): show the main window.
    case normal
    /// `--widget`: start with only the widget (login item).
    case widget
    /// `--background`: started by the CLI / a URL; menu bar only.
    case background
}

/// Menu bar app (the macOS counterpart of the Windows tray icon).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    let controller = AudioController()
    private let mode: LaunchMode
    private var statusItem: NSStatusItem?
    private var mainWindow: NSWindow?
    private var widgetMenuItem: NSMenuItem?
    private var topmostMenuItem: NSMenuItem?
    private var loginMenuItem: NSMenuItem?
    private lazy var widget = WidgetPanelController(controller: controller) { [weak self] in
        self?.showMainWindow()
    }

    init(mode: LaunchMode) {
        self.mode = mode
        super.init()
    }

    // MARK: - App lifecycle

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Serve CLI requests as early as possible (the CLI may have launched us).
        ControlChannel.handler = { [weak self] args in
            self?.handleControl(args) ?? CommandResult(code: 1, out: "", err: "error: app is shutting down\n")
        }
        ControlChannel.startServer()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        setupStatusItem()
        controller.start()

        if mode == .widget || controller.settings.widgetVisible {
            widget.show()
        }
        // Launched to open an audiooutputcontrol:// URL -> stay in the background.
        let isDefaultLaunch = (notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool) ?? true
        if mode == .normal && isDefaultLaunch {
            showMainWindow()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.shutdown()
    }

    /// audiooutputcontrol://<command>/<arg>/<arg>  e.g. audiooutputcontrol://set-volume/spotify/+10
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard url.scheme?.lowercased() == "audiooutputcontrol",
                  let command = url.host, !command.isEmpty else { continue }
            let args = [command] + url.pathComponents.filter { $0 != "/" }
            let result = CommandProcessor.run(args, controller: controller)
            if result.code != 0 {
                NSLog("AudioOutputControl: \(url.absoluteString) failed: \(result.err)")
            }
        }
    }

    private func handleControl(_ args: [String]) -> CommandResult {
        if args.first == "__activate" {
            switch args.count > 1 ? args[1] : "main" {
            case "widget": widget.show()
            case "none": break
            default: showMainWindow()
            }
            return CommandResult()
        }
        return CommandProcessor.run(args, controller: controller)
    }

    // MARK: - Main window

    func showMainWindow() {
        if mainWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 720),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                  backing: .buffered, defer: false)
            window.title = "Audio Output Control"
            window.titlebarAppearsTransparent = true
            window.backgroundColor = Theme.windowBgNS
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: MainView(controller: controller))
            window.delegate = self
            window.center()
            window.setFrameAutosaveName("MainWindow")
            mainWindow = window
        }
        // Show in the Dock / Cmd-Tab while the window is open.
        NSApp.setActivationPolicy(.regular)
        mainWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) === mainWindow {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    // MARK: - Menu bar

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let image = NSImage(systemSymbolName: "speaker.wave.2.fill", accessibilityDescription: "Audio Output Control") {
            image.isTemplate = true
            item.button?.image = image
        }
        item.button?.toolTip = "Audio Output Control"

        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(menuItem(tr("メインウィンドウを開く", "Open Main Window"), #selector(openMainWindow)))

        let widgetItem = menuItem(tr("ウィジェットを表示", "Show Widget"), #selector(toggleWidget))
        menu.addItem(widgetItem)
        widgetMenuItem = widgetItem

        let topmostItem = menuItem(tr("ウィジェットを最前面に表示", "Keep Widget on Top"), #selector(toggleTopmost))
        topmostItem.toolTip = tr("OFF にすると壁紙の直上(他のウィンドウの背面)に表示し、デスクトップ表示でも隠れません",
                                 "When off, the widget sits on the desktop behind other windows and stays visible on Show Desktop")
        menu.addItem(topmostItem)
        topmostMenuItem = topmostItem

        menu.addItem(.separator())
        let loginItem = menuItem(tr("ログイン時に起動(ウィジェット モード)", "Start at Login (Widget Mode)"),
                                 #selector(toggleLoginItem))
        menu.addItem(loginItem)
        loginMenuItem = loginItem

        menu.addItem(.separator())
        menu.addItem(menuItem(tr("Audio Output Control を終了", "Quit Audio Output Control"), #selector(quit), key: "q"))

        item.menu = menu
        statusItem = item
    }

    private func menuItem(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        widgetMenuItem?.state = widget.isVisible ? .on : .off
        topmostMenuItem?.state = controller.settings.widgetTopmost ? .on : .off
        loginMenuItem?.state = LoginItem.isEnabled ? .on : .off
    }

    @objc private func openMainWindow() {
        showMainWindow()
    }

    @objc private func toggleWidget() {
        widget.toggle()
    }

    @objc private func toggleTopmost() {
        controller.updateSettings { $0.widgetTopmost.toggle() }
        widget.applyLevel()
    }

    @objc private func toggleLoginItem() {
        do {
            try LoginItem.setEnabled(!LoginItem.isEnabled)
        } catch {
            let alert = NSAlert(error: error)
            alert.runModal()
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

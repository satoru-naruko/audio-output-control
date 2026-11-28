import AppKit
import Combine
import SwiftUI

/// Borderless, non-activating panel that hosts the widget.
final class WidgetPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Desktop widget window. Two modes (settings.widgetTopmost):
///  - topmost (default): floats above other windows on every Space
///  - desktop: sits just above the wallpaper, behind normal windows, and stays
///    put during "Show Desktop" / Mission Control (Rainmeter-style)
@MainActor
final class WidgetPanelController: NSObject, NSWindowDelegate {
    private let controller: AudioController
    private let onOpenMain: () -> Void
    private var panel: WidgetPanel?
    private var hostingView: NSHostingView<WidgetView>?
    private var subscription: AnyCancellable?
    /// Top-left corner the widget stays anchored to while its height changes.
    private var anchor: NSPoint?
    private var isAdjusting = false
    private var fitScheduled = false

    init(controller: AudioController, onOpenMain: @escaping () -> Void) {
        self.controller = controller
        self.onOpenMain = onOpenMain
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    func show() {
        let panel = self.panel ?? makePanel()
        applyLevel()
        fitToContent()
        panel.orderFrontRegardless()
        if !controller.settings.widgetVisible {
            controller.updateSettings { $0.widgetVisible = true }
        }
    }

    func hide() {
        panel?.orderOut(nil)
        if controller.settings.widgetVisible {
            controller.updateSettings { $0.widgetVisible = false }
        }
    }

    func toggle() {
        if isVisible { hide() } else { show() }
    }

    func applyLevel() {
        guard let panel else { return }
        if controller.settings.widgetTopmost {
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        } else {
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        }
    }

    private func makePanel() -> WidgetPanel {
        let view = WidgetView(
            controller: controller,
            onOpenMain: { [weak self] in self?.onOpenMain() },
            onHide: { [weak self] in self?.hide() })
        let hosting = NSHostingView(rootView: view)

        let panel = WidgetPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 240),
                                styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.contentView = hosting
        panel.delegate = self
        self.panel = panel
        self.hostingView = hosting

        let size = hosting.fittingSize
        if size.width > 0, size.height > 0 { panel.setContentSize(size) }

        // Restore the saved position if it is still on a connected screen,
        // otherwise start in the top-right corner of the main screen.
        if let x = controller.settings.widgetX, let y = controller.settings.widgetY,
           NSScreen.screens.contains(where: { $0.visibleFrame.contains(NSPoint(x: x + 20, y: y - 20)) }) {
            anchor = NSPoint(x: x, y: y)
        } else if let screen = NSScreen.main {
            let frame = screen.visibleFrame
            anchor = NSPoint(x: frame.maxX - panel.frame.width - 24, y: frame.maxY - 24)
        }
        if let anchor {
            isAdjusting = true
            panel.setFrameTopLeftPoint(anchor)
            isAdjusting = false
        }

        // Grow/shrink with the content (apps appearing/disappearing), keeping the top edge fixed.
        // A refresh publishes several properties; coalesce them into one layout pass.
        subscription = controller.objectWillChange.sink { [weak self] _ in
            guard let self, !self.fitScheduled else { return }
            self.fitScheduled = true
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    self?.fitScheduled = false
                    self?.fitToContent()
                }
            }
        }
        return panel
    }

    private func fitToContent() {
        guard let panel, let hostingView else { return }
        let size = hostingView.fittingSize
        guard size.width > 0, size.height > 0, panel.frame.size != size else { return }
        let topLeft = anchor ?? NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
        isAdjusting = true
        panel.setContentSize(size)
        panel.setFrameTopLeftPoint(topLeft)
        isAdjusting = false
    }

    func windowDidMove(_ notification: Notification) {
        guard let panel, !isAdjusting else { return }
        let topLeft = NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
        anchor = topLeft
        controller.updateSettings {
            $0.widgetX = Double(topLeft.x)
            $0.widgetY = Double(topLeft.y)
        }
    }
}

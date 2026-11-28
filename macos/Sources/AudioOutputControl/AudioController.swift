import AppKit
import Combine
import CoreAudio

/// Snapshot of one audio app for the UI / CLI.
struct AudioApp: Identifiable {
    let key: String
    let name: String
    let bundleID: String?
    let pids: [pid_t]
    let isPlaying: Bool
    let icon: NSImage?
    let searchTerms: [String]
    let volume: Float
    let muted: Bool
    /// nil = follows the system default device.
    let deviceUID: String?
    let routeError: String?
    let isPinned: Bool

    var id: String { key }

    var detail: String {
        let pidText = "PID " + pids.map { String($0) }.joined(separator: ", ")
        if let bundleID { return "\(bundleID) · \(pidText)" }
        return pidText
    }
}

/// Shared state for the main window, the widget, the menu bar and the CLI
/// server: device list, per-app rules and the live process-tap routes.
@MainActor
final class AudioController: ObservableObject {
    @Published private(set) var devices: [OutputDevice] = []
    @Published private(set) var defaultDeviceUID: String?
    @Published private(set) var masterVolume: Float?
    @Published private(set) var masterMuted = false
    @Published private(set) var apps: [AudioApp] = []
    @Published private(set) var settings: Settings

    private var groups: [AudioAppGroup] = []
    private var routes: [String: ProcessTapRoute] = [:]
    private var routeErrors: [String: String] = [:]
    /// Route signature that last failed, so a broken route is not retried every poll.
    private var failedSignatures: [String: String] = [:]
    private var iconCache: [String: NSImage] = [:]
    private var timer: Timer?
    private var pendingSave: DispatchWorkItem?

    init() {
        settings = Settings.load()
    }

    /// Max rows in the widget, which grows with its content and must stay on screen.
    static let widgetRowLimit = 10

    /// Pinned apps if any; otherwise apps that are playing or have a custom
    /// setting. (The HAL lists every process that ever opened audio, which is
    /// far more than Windows' sessions, so "all apps" would overflow the screen.)
    var widgetApps: [AudioApp] {
        let pinned = apps.filter(\.isPinned)
        let visible = pinned.isEmpty
            ? apps.filter { $0.isPlaying || settings.appRules[$0.key] != nil }
            : pinned
        return Array(visible.prefix(Self.widgetRowLimit))
    }

    var hasRouteErrors: Bool { apps.contains { $0.routeError != nil } }

    // MARK: - Lifecycle

    func start() {
        guard timer == nil else { return }
        refresh()
        // Scheduled in the default run loop mode only, so it pauses while a
        // slider is being dragged or a menu is open (same as the Windows poll).
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh()
            }
        }
    }

    func shutdown() {
        timer?.invalidate()
        timer = nil
        routes.removeAll()
        saveNow()
    }

    func refresh() {
        let currentDevices = OutputDevices.all()
        if currentDevices != devices { devices = currentDevices }
        let defaultUID = OutputDevices.defaultOutputUID()
        if defaultUID != defaultDeviceUID { defaultDeviceUID = defaultUID }
        refreshMaster()
        groups = AudioProcesses.groups(excluding: getpid())
        reconcile()
        rebuildApps()
    }

    private func refreshMaster() {
        // Assign only on change: every @Published write re-renders all views.
        let id = OutputDevices.defaultOutputID()
        let volume = id.flatMap { OutputDevices.volume($0) }
        let muted = id.flatMap { OutputDevices.isMuted($0) } ?? false
        if volume != masterVolume { masterVolume = volume }
        if muted != masterMuted { masterMuted = muted }
    }

    // MARK: - Per-app operations

    func setVolume(_ key: String, _ volume: Float) {
        updateRule(key) { $0.volume = min(max(volume, 0), 1) }
    }

    func setMuted(_ key: String, _ muted: Bool) {
        updateRule(key) { $0.muted = muted }
    }

    func toggleMute(_ key: String) {
        let muted = settings.appRules[key]?.muted ?? false
        setMuted(key, !muted)
    }

    /// nil = follow the system default device.
    func setDevice(_ key: String, _ uid: String?) {
        updateRule(key) { $0.deviceUID = uid }
    }

    func togglePin(_ key: String) {
        if let index = settings.pinnedApps.firstIndex(of: key) {
            settings.pinnedApps.remove(at: index)
        } else {
            settings.pinnedApps.append(key)
        }
        rebuildApps()
        scheduleSave()
    }

    private func updateRule(_ key: String, _ change: (inout AppRule) -> Void) {
        var rule = settings.appRules[key] ?? AppRule()
        change(&rule)
        settings.appRules[key] = rule.needsRoute ? rule : nil
        failedSignatures[key] = nil
        reconcile()
        rebuildApps()
        scheduleSave()
    }

    // MARK: - Device operations

    func setDefaultDevice(_ uid: String) {
        guard let device = devices.first(where: { $0.uid == uid }) else { return }
        do {
            try OutputDevices.setDefault(device.id)
        } catch {
            NSLog("AudioOutputControl: \(error)")
        }
        refresh()
    }

    func setMasterVolume(_ volume: Float) {
        guard let id = OutputDevices.defaultOutputID() else { return }
        try? OutputDevices.setVolume(id, volume)
        masterVolume = OutputDevices.volume(id) ?? volume
    }

    func toggleMasterMute() {
        guard let id = OutputDevices.defaultOutputID() else { return }
        try? OutputDevices.setMuted(id, !masterMuted)
        refreshMaster()
    }

    func updateSettings(_ change: (inout Settings) -> Void) {
        change(&settings)
        scheduleSave()
    }

    // MARK: - Lookup (CLI)

    func findApp(_ query: String) throws -> (app: AudioApp, note: String?) {
        let q = query.lowercased()
        if let exact = apps.first(where: { app in
            app.key == q || app.searchTerms.contains { $0.lowercased() == q }
        }) {
            return (exact, nil)
        }
        let matches = apps.filter { app in
            app.searchTerms.contains { $0.lowercased().contains(q) }
        }
        guard let first = matches.first else {
            throw CLIError("no audio app matches '\(query)'. Currently active: "
                + apps.map(\.name).joined(separator: ", "))
        }
        let note = matches.count > 1
            ? "note: multiple matches (\(matches.map(\.name).joined(separator: ", "))), using '\(first.name)'"
            : nil
        return (first, note)
    }

    // MARK: - Routing

    /// Brings the live process taps in line with the rules.
    private func reconcile() {
        let defaultUID = OutputDevices.defaultOutputUID()
        var wanted = Set<String>()

        for group in groups {
            guard let rule = settings.appRules[group.key], rule.needsRoute else { continue }
            // A routed device that is disconnected falls back to the system default.
            let target = devices.first(where: { $0.uid == rule.deviceUID })
                ?? devices.first(where: { $0.uid == defaultUID })
            guard let target else { continue }
            wanted.insert(group.key)

            let objects = group.objectIDs.sorted()
            if let route = routes[group.key], route.outputUID == target.uid, route.processObjectIDs == objects {
                route.gain = rule.gain
                continue
            }

            let signature = "\(target.uid)|\(objects)"
            if failedSignatures[group.key] == signature { continue }

            routes[group.key] = nil // tear down the old tap before tapping again
            do {
                routes[group.key] = try ProcessTapRoute(processObjectIDs: objects, output: target, gain: rule.gain)
                routeErrors[group.key] = nil
                failedSignatures[group.key] = nil
            } catch {
                routeErrors[group.key] = String(describing: error)
                failedSignatures[group.key] = signature
                NSLog("AudioOutputControl: routing \(group.name) failed: \(error)")
            }
        }

        for key in Array(routes.keys) where !wanted.contains(key) {
            routes[key] = nil
        }
        for key in Array(routeErrors.keys) where !wanted.contains(key) {
            routeErrors[key] = nil
        }
    }

    private func rebuildApps() {
        let pinned = Set(settings.pinnedApps)
        apps = groups.map { group in
            let rule = settings.appRules[group.key] ?? AppRule()
            return AudioApp(
                key: group.key, name: group.name, bundleID: group.bundleID, pids: group.pids,
                isPlaying: group.isPlaying, icon: icon(for: group), searchTerms: group.searchTerms,
                volume: rule.volume, muted: rule.muted, deviceUID: rule.deviceUID,
                routeError: routeErrors[group.key], isPinned: pinned.contains(group.key))
        }
    }

    private func icon(for group: AudioAppGroup) -> NSImage? {
        if let cached = iconCache[group.key] { return cached }
        let image = NSRunningApplication(processIdentifier: group.ownerPID)?.icon
            ?? group.appPath.map { NSWorkspace.shared.icon(forFile: $0) }
        if let image { iconCache[group.key] = image }
        return image
    }

    // MARK: - Persistence

    private func scheduleSave() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.saveNow()
            }
        }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func saveNow() {
        pendingSave?.cancel()
        pendingSave = nil
        settings.save()
    }
}

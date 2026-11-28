import AppKit
import CoreAudio
import Darwin

/// One "app" in the UI: every Core Audio process object that belongs to the
/// same application (e.g. Chrome's audio helper is grouped under Chrome).
struct AudioAppGroup {
    let key: String
    let name: String
    let bundleID: String?
    let appPath: String?
    let ownerPID: pid_t
    let searchTerms: [String]
    var pids: [pid_t]
    var objectIDs: [AudioObjectID]
    var isPlaying: Bool
}

/// Enumerates processes known to the audio HAL (kAudioHardwarePropertyProcessObjectList,
/// the macOS equivalent of Windows audio sessions) and groups them per app.
@MainActor
enum AudioProcesses {
    private struct Owner {
        let pid: pid_t
        let key: String
        let name: String
        let bundleID: String?
        let appPath: String?
        let searchTerms: [String]
    }

    private static var ownerCache: [pid_t: Owner] = [:]

    // Helper processes (WebKit GPU process, Chrome audio service, ...) are
    // attributed to the app responsible for them. The function is private
    // libsystem API, so it is looked up at runtime and optional.
    private typealias ResponsibleFunction = @convention(c) (pid_t) -> pid_t
    private static let responsibleFunction: ResponsibleFunction? = {
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        guard let symbol = dlsym(rtldDefault, "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(symbol, to: ResponsibleFunction.self)
    }()

    static func groups(excluding ownPID: pid_t) -> [AudioAppGroup] {
        var groups: [String: AudioAppGroup] = [:]
        var seenPIDs = Set<pid_t>()
        let objects = AudioObject.getArray(AudioObject.system, kAudioHardwarePropertyProcessObjectList,
                                           initial: AudioObjectID(0))
        for object in objects {
            guard let pid = AudioObject.get(object, kAudioProcessPropertyPID, initial: pid_t(-1)),
                  pid > 0, pid != ownPID else { continue }
            seenPIDs.insert(pid)
            let owner = resolveOwner(pid: pid, hint: AudioObject.getString(object, kAudioProcessPropertyBundleID))
            if owner.pid == ownPID { continue }
            let playing = (AudioObject.get(object, kAudioProcessPropertyIsRunningOutput,
                                           initial: UInt32(0)) ?? 0) != 0
            if var group = groups[owner.key] {
                group.pids.append(pid)
                group.objectIDs.append(object)
                group.isPlaying = group.isPlaying || playing
                groups[owner.key] = group
            } else {
                groups[owner.key] = AudioAppGroup(
                    key: owner.key, name: owner.name, bundleID: owner.bundleID, appPath: owner.appPath,
                    ownerPID: owner.pid, searchTerms: owner.searchTerms,
                    pids: [pid], objectIDs: [object], isPlaying: playing)
            }
        }
        ownerCache = ownerCache.filter { seenPIDs.contains($0.key) }
        return groups.values.sorted { a, b in
            a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    private static func resolveOwner(pid: pid_t, hint: String?) -> Owner {
        if let cached = ownerCache[pid] { return cached }

        var ownerPID = pid
        if let responsible = responsibleFunction?(pid), responsible > 0 {
            ownerPID = responsible
        }
        let executable = executablePath(ownerPID) ?? executablePath(pid)
        let appPath = executable.flatMap(outermostAppBundle)
        let running = NSRunningApplication(processIdentifier: ownerPID)
        let bundleID = running?.bundleIdentifier ?? appPath.flatMap { Bundle(path: $0)?.bundleIdentifier } ?? hint
        let executableName = executable.map { ($0 as NSString).lastPathComponent } ?? "pid \(pid)"
        var name = running?.localizedName ?? appPath.map(displayName) ?? executableName
        if name.isEmpty { name = executableName }

        var terms = [name, executableName]
        if let bundleID { terms.append(bundleID) }
        if let appPath { terms.append(displayName(appPath)) }

        let owner = Owner(pid: ownerPID, key: (bundleID ?? executableName).lowercased(), name: name,
                          bundleID: bundleID, appPath: appPath, searchTerms: terms)
        ownerCache[pid] = owner
        return owner
    }

    private static func executablePath(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(cString: buffer)
    }

    /// "/Applications/Google Chrome.app/Contents/Frameworks/.../Helper.app/..." -> "/Applications/Google Chrome.app"
    private static func outermostAppBundle(_ path: String) -> String? {
        if let range = path.range(of: ".app/") {
            return String(path[..<range.lowerBound]) + ".app"
        }
        return path.hasSuffix(".app") ? path : nil
    }

    private static func displayName(_ appPath: String) -> String {
        var name = FileManager.default.displayName(atPath: appPath)
        if name.hasSuffix(".app") { name.removeLast(4) }
        return name
    }
}

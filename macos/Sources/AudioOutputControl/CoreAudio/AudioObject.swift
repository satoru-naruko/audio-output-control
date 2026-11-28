import CoreAudio
import Foundation

/// Error carrying a Core Audio OSStatus.
struct CoreAudioError: Error, CustomStringConvertible {
    let status: OSStatus
    let operation: String

    var description: String {
        "\(operation) failed (OSStatus \(status)\(CoreAudioError.fourCC(status)))"
    }

    static func check(_ status: OSStatus, _ operation: String) throws {
        if status != noErr {
            throw CoreAudioError(status: status, operation: operation)
        }
    }

    /// Renders codes such as 'who?' that are four printable characters.
    private static func fourCC(_ status: OSStatus) -> String {
        let n = UInt32(bitPattern: status)
        let bytes = [UInt8((n >> 24) & 0xFF), UInt8((n >> 16) & 0xFF), UInt8((n >> 8) & 0xFF), UInt8(n & 0xFF)]
        guard bytes.allSatisfy({ $0 >= 32 && $0 < 127 }),
              let text = String(bytes: bytes, encoding: .ascii) else { return "" }
        return " '\(text)'"
    }
}

/// Thin helpers over AudioObjectGetPropertyData & co.
enum AudioObject {
    static let system = AudioObjectID(kAudioObjectSystemObject)
    static let unknown = AudioObjectID(kAudioObjectUnknown)

    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                        _ element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    /// Reads a fixed-size property value; nil if the object does not have it.
    static func get<Value>(_ object: AudioObjectID,
                           _ selector: AudioObjectPropertySelector,
                           scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                           element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain,
                           initial: Value) -> Value? {
        var addr = address(selector, scope, element)
        var value = initial
        var size = UInt32(MemoryLayout<Value>.size)
        let status = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(object, &addr, 0, nil, &size, pointer)
        }
        return status == noErr ? value : nil
    }

    /// Reads a CFString property (returned retained by the HAL).
    static func getString(_ object: AudioObjectID,
                          _ selector: AudioObjectPropertySelector,
                          scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> String? {
        var addr = address(selector, scope)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(object, &addr, 0, nil, &size, pointer)
        }
        guard status == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    /// Reads a variable-length array property.
    static func getArray<Element>(_ object: AudioObjectID,
                                  _ selector: AudioObjectPropertySelector,
                                  scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                                  initial: Element) -> [Element] {
        var addr = address(selector, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &addr, 0, nil, &size) == noErr, size > 0 else {
            return []
        }
        let stride = MemoryLayout<Element>.stride
        var values = [Element](repeating: initial, count: Int(size) / stride)
        guard !values.isEmpty else { return [] }
        let status = values.withUnsafeMutableBytes { buffer in
            AudioObjectGetPropertyData(object, &addr, 0, nil, &size, buffer.baseAddress!)
        }
        guard status == noErr else { return [] }
        return Array(values.prefix(Int(size) / stride))
    }

    static func set<Value>(_ object: AudioObjectID,
                           _ selector: AudioObjectPropertySelector,
                           scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                           element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain,
                           value: Value) -> OSStatus {
        var addr = address(selector, scope, element)
        var copy = value
        let size = UInt32(MemoryLayout<Value>.size)
        return withUnsafePointer(to: &copy) { pointer in
            AudioObjectSetPropertyData(object, &addr, 0, nil, size, pointer)
        }
    }

    static func isSettable(_ object: AudioObjectID,
                           _ selector: AudioObjectPropertySelector,
                           scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                           element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> Bool {
        var addr = address(selector, scope, element)
        var settable: DarwinBoolean = false
        let status = AudioObjectIsPropertySettable(object, &addr, &settable)
        return status == noErr && settable.boolValue
    }
}

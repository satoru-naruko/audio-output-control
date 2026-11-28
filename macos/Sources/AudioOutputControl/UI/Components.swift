import AppKit
import SwiftUI

/// Same palette as the Windows dark theme (Themes/Dark.xaml).
enum Theme {
    static let windowBg = Color(hex: 0x0F1218)
    static let cardBg = Color(hex: 0x181D26)
    static let cardBorder = Color(hex: 0x242B38)
    static let controlBg = Color(hex: 0x202734)
    static let accent = Color(hex: 0x5B8DEF)
    static let text = Color(hex: 0xE8EBF2)
    static let textDim = Color(hex: 0x8C96A8)
    static let muted = Color(hex: 0xE8556D)

    static let windowBgNS = NSColor(srgbRed: 0x0F / 255.0, green: 0x12 / 255.0, blue: 0x18 / 255.0, alpha: 1)
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

struct AppIconView: View {
    let image: NSImage?
    var size: CGFloat = 30

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
            } else {
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: size * 0.5))
                    .foregroundColor(Theme.textDim)
                    .frame(width: size, height: size)
                    .background(RoundedRectangle(cornerRadius: size * 0.25).fill(Theme.controlBg))
            }
        }
        .frame(width: size, height: size)
    }
}

struct IconButton: View {
    let systemName: String
    var color: Color = Theme.textDim
    var size: CGFloat = 13
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .medium))
                .foregroundColor(color)
                .frame(width: size + 15, height: size + 15)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

struct MuteButton: View {
    let muted: Bool
    var size: CGFloat = 13
    let action: () -> Void

    var body: some View {
        IconButton(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                   color: muted ? Theme.muted : Theme.textDim,
                   size: size,
                   help: tr("ミュート切替", "Toggle mute"),
                   action: action)
    }
}

/// Volume slider + percentage label.
struct VolumeSlider: View {
    let value: Float
    var enabled = true
    var labelWidth: CGFloat = 38
    let onChange: (Float) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Slider(value: Binding(get: { Double(value) }, set: { onChange(Float($0)) }), in: 0...1)
                .tint(Theme.accent)
                .controlSize(.small)
                .disabled(!enabled)
            Text(enabled ? "\(Int((value * 100).rounded()))%" : "—")
                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                .foregroundColor(Theme.textDim)
                .frame(width: labelWidth, alignment: .trailing)
        }
    }
}

/// Output-device dropdown. `selection` nil = "system default".
struct DevicePicker: View {
    private static let defaultTag = "__system_default__"

    let devices: [OutputDevice]
    let selection: String?
    var includeDefaultOption = true
    let onSelect: (String?) -> Void

    var body: some View {
        Picker("", selection: Binding<String>(
            get: { selection ?? Self.defaultTag },
            set: { onSelect($0 == Self.defaultTag ? nil : $0) }
        )) {
            if includeDefaultOption {
                Text(tr("既定のデバイス", "System default")).tag(Self.defaultTag)
                Divider()
            }
            ForEach(devices) { device in
                Text(device.name).tag(device.uid)
            }
            if let selection, selection != Self.defaultTag, !devices.contains(where: { $0.uid == selection }) {
                Text(tr("(未接続のデバイス)", "(disconnected device)")).tag(selection)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
    }
}

/// Compact device chooser for the widget: a speaker button that opens a menu.
struct DeviceMenuButton: View {
    let devices: [OutputDevice]
    let selection: String?
    let onSelect: (String?) -> Void

    var body: some View {
        Menu {
            Button {
                onSelect(nil)
            } label: {
                if selection == nil {
                    Label(tr("既定のデバイス", "System default"), systemImage: "checkmark")
                } else {
                    Text(tr("既定のデバイス", "System default"))
                }
            }
            Divider()
            ForEach(devices) { device in
                Button {
                    onSelect(device.uid)
                } label: {
                    if selection == device.uid {
                        Label(device.name, systemImage: "checkmark")
                    } else {
                        Text(device.name)
                    }
                }
            }
        } label: {
            Image(systemName: selection == nil ? "hifispeaker" : "hifispeaker.fill")
                .foregroundColor(selection == nil ? Theme.textDim : Theme.accent)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(tr("出力先", "Output device"))
    }
}

/// Lets an area of a borderless window drag the window.
struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }

    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

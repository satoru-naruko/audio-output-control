import SwiftUI

/// Compact desktop widget: default device + master volume + per-app rows.
struct WidgetView: View {
    @ObservedObject var controller: AudioController
    let onOpenMain: () -> Void
    let onHide: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            DevicePicker(devices: controller.devices, selection: controller.defaultDeviceUID,
                         includeDefaultOption: false) { uid in
                if let uid { controller.setDefaultDevice(uid) }
            }
            .controlSize(.small)
            HStack(spacing: 4) {
                MuteButton(muted: controller.masterMuted, size: 11) { controller.toggleMasterMute() }
                VolumeSlider(value: controller.masterVolume ?? 0, enabled: controller.masterVolume != nil,
                             labelWidth: 34) {
                    controller.setMasterVolume($0)
                }
            }

            Rectangle().fill(Theme.cardBorder).frame(height: 1)

            let apps = controller.widgetApps
            if apps.isEmpty {
                Text(tr("表示できる音声アプリがありません", "No audio apps to show"))
                    .font(.system(size: 11))
                    .foregroundColor(Theme.textDim)
                    .padding(.vertical, 4)
            } else {
                ForEach(apps) { app in
                    WidgetAppRow(app: app, controller: controller)
                }
            }
        }
        .padding(12)
        .frame(width: 300)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.windowBg.opacity(0.94)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.cardBorder))
        .foregroundColor(Theme.text)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "speaker.wave.2.fill")
                .font(.system(size: 11))
                .foregroundColor(Theme.accent)
            Text("AUDIO")
                .font(.system(size: 11, weight: .semibold))
                .tracking(1.5)
                .foregroundColor(Theme.textDim)
            Spacer()
            IconButton(systemName: "macwindow", size: 11, help: tr("メインウィンドウを開く", "Open main window"),
                       action: onOpenMain)
            IconButton(systemName: "minus", size: 11, help: tr("ウィジェットを隠す", "Hide widget"),
                       action: onHide)
        }
        .background(WindowDragArea())
    }
}

private struct WidgetAppRow: View {
    let app: AudioApp
    @ObservedObject var controller: AudioController

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                AppIconView(image: app.icon, size: 16)
                Text(app.name)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 4)
                DeviceMenuButton(devices: controller.devices, selection: app.deviceUID) { uid in
                    controller.setDevice(app.key, uid)
                }
            }
            HStack(spacing: 4) {
                MuteButton(muted: app.muted, size: 11) { controller.toggleMute(app.key) }
                VolumeSlider(value: app.volume, labelWidth: 34) { controller.setVolume(app.key, $0) }
            }
        }
    }
}

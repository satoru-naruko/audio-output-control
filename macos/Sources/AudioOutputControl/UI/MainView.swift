import AppKit
import SwiftUI

struct MainView: View {
    @ObservedObject var controller: AudioController

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            defaultDeviceCard
            if controller.hasRouteErrors {
                permissionNotice
            }
            Text(tr("アプリ", "Apps"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Theme.textDim)
                .padding(.leading, 2)
            if controller.apps.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(controller.apps) { app in
                            AppCard(app: app, controller: controller)
                        }
                    }
                    .padding(.bottom, 4)
                }
            }
            Text(tr("アプリ毎の出力先・音量は Audio Output Control の起動中のみ有効です(終了すると元に戻ります)。",
                    "Per-app devices and volumes apply while Audio Output Control is running (they revert when it quits)."))
                .font(.system(size: 10.5))
                .foregroundColor(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(minWidth: 540, minHeight: 560, alignment: .top)
        .background(Theme.windowBg)
        .foregroundColor(Theme.text)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Audio Output Control")
                    .font(.system(size: 19, weight: .semibold))
                Text(tr("アプリごとの音量と出力先", "Per-app volume and output device"))
                    .font(.system(size: 11.5))
                    .foregroundColor(Theme.textDim)
            }
            Spacer()
            IconButton(systemName: "arrow.clockwise", help: tr("更新", "Refresh")) {
                controller.refresh()
            }
        }
    }

    private var defaultDeviceCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(tr("既定の出力デバイス", "Default output device"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.textDim)
                Spacer()
                DevicePicker(devices: controller.devices, selection: controller.defaultDeviceUID,
                             includeDefaultOption: false) { uid in
                    if let uid { controller.setDefaultDevice(uid) }
                }
                .frame(width: 260)
            }
            HStack(spacing: 6) {
                MuteButton(muted: controller.masterMuted) { controller.toggleMasterMute() }
                VolumeSlider(value: controller.masterVolume ?? 0, enabled: controller.masterVolume != nil) {
                    controller.setMasterVolume($0)
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.cardBg))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.cardBorder))
    }

    private var permissionNotice: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(Theme.muted)
            VStack(alignment: .leading, spacing: 6) {
                Text(tr("一部のアプリの音声を切り替えられませんでした。",
                        "Some apps could not be routed."))
                    .font(.system(size: 12, weight: .semibold))
                Text(tr("「システム設定 → プライバシーとセキュリティ → 画面収録とシステムオーディオ録音」で Audio Output Control のシステムオーディオ録音を許可してください。",
                        "Allow system audio recording for Audio Output Control in System Settings → Privacy & Security → Screen & System Audio Recording."))
                    .font(.system(size: 11))
                    .foregroundColor(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
                Button(tr("システム設定を開く", "Open System Settings")) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .controlSize(.small)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.muted.opacity(0.12)))
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Spacer()
            Image(systemName: "speaker.wave.2")
                .font(.system(size: 28))
                .foregroundColor(Theme.textDim)
            Text(tr("音声を使っているアプリがありません\nアプリで音声を再生すると表示されます",
                    "No apps are using audio.\nApps appear here once they play sound."))
                .multilineTextAlignment(.center)
                .font(.system(size: 12))
                .foregroundColor(Theme.textDim)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct AppCard: View {
    let app: AudioApp
    @ObservedObject var controller: AudioController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                AppIconView(image: app.icon, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(app.name)
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                        if app.isPlaying {
                            Circle().fill(Theme.accent).frame(width: 6, height: 6)
                                .help(tr("再生中", "Playing"))
                        }
                    }
                    Text(app.detail)
                        .font(.system(size: 11))
                        .foregroundColor(Theme.textDim)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                IconButton(systemName: app.isPinned ? "pin.fill" : "pin",
                           color: app.isPinned ? Theme.accent : Theme.textDim,
                           help: tr("ウィジェットにピン留め", "Pin to widget")) {
                    controller.togglePin(app.key)
                }
                DevicePicker(devices: controller.devices, selection: app.deviceUID) { uid in
                    controller.setDevice(app.key, uid)
                }
                .frame(width: 200)
            }
            HStack(spacing: 6) {
                MuteButton(muted: app.muted) { controller.toggleMute(app.key) }
                VolumeSlider(value: app.volume) { controller.setVolume(app.key, $0) }
            }
            if let error = app.routeError {
                Text(error)
                    .font(.system(size: 10.5))
                    .foregroundColor(Theme.muted)
                    .lineLimit(2)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.cardBg))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.cardBorder))
    }
}

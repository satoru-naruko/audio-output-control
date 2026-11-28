# Audio Output Control for macOS

Windows版と同じく、アプリ毎の **出力先デバイス** と **音量/ミュート** を制御する macOS 版です。
メニューバー常駐アプリ・デスクトップウィジェット・CLI(Stream Deck連携)を1つのアプリで提供します。

- 対応OS: **macOS 14.4 (Sonoma) 以降 / Intel Mac (x86_64)**
- 実装: Swift + SwiftUI / AppKit(Windows版の C#/WPF とは別実装。`macos/` 以下で完結)

## Windows版との違い(仕組み)

macOS にはアプリ毎の出力先を切り替える公開APIがないため、macOS 14.2 で追加された
**Core Audio Process Tap** を使っています。

```text
対象アプリの音声 ──(Process Tap: 元の出力はミュート)──▶ 非公開の集約デバイス
                                         [入力: Tap / 出力: 選んだデバイス] ──(音量を掛けてコピー)──▶ スピーカー
```

このため次の点が Windows 版と異なります。

| 項目 | Windows | macOS |
|---|---|---|
| アプリ毎の出力先/音量の保持 | Windows 側に永続化 | **本アプリの起動中のみ有効**(設定は保存され、起動時・アプリ出現時に自動で再適用) |
| 必要な許可 | なし | 初回に「**システムオーディオ録音**」の許可が必要 |
| 変更していないアプリ | — | Tap を作らないので一切影響なし |
| タスクトレイ | 通知領域アイコン | メニューバーのスピーカーアイコン |
| ウィジェット最背面モード | 壁紙直上 / Win+D 対応は別オプション | 「最前面」OFF で壁紙直上に表示し、デスクトップ表示(Mission Control)でも隠れない |

## インストール

1. `AudioOutputControl-<version>-macOS-x86_64.pkg` を開いてインストーラーに従う
   - **日本語 / English** の2言語(macOS の言語設定で自動選択)
   - アプリは `/Applications/AudioOutputControl.app`、CLI は `/usr/local/bin/audio-output-control`
   - オプション「**ログイン時に自動的に起動する(ウィジェット モード)**」— 既定でON
     (「インストールの種類」→「カスタマイズ」で外せます。`~/Library/LaunchAgents` に登録)
2. インストール完了後、アプリが起動しメニューバーにスピーカーアイコンが出ます
3. 初めてアプリの出力先や音量を変えたときに表示される許可ダイアログで **許可** します。
   許可しなかった場合は「システム設定 → プライバシーとセキュリティ → 画面収録とシステムオーディオ録音」
   の「システムオーディオ録音のみ」で Audio Output Control をONにしてください

> **署名について**: Apple Developer ID で署名していないビルドの .pkg はダウンロード後に
> 「開発元を検証できません」と表示されます。その場合は
> 「システム設定 → プライバシーとセキュリティ」の下部にある「このまま開く」を押すか、
> ターミナルで `xattr -d com.apple.quarantine AudioOutputControl-*.pkg` を実行してから開いてください。
> (Developer ID を持っている場合は後述の環境変数でビルド時に署名できます)

### アンインストール

```bash
sudo /Applications/AudioOutputControl.app/Contents/Resources/uninstall.sh
```

設定ファイル `~/Library/Application Support/AudioOutputControl/settings.json` は残ります。

## ビルド(Intel Mac 上で)

Xcode 15.3 以降、または Command Line Tools(`xcode-select --install`)が必要です。

```bash
bash macos/scripts/build-pkg.sh
```

アプリのReleaseビルド(x86_64)→ `.app` 組み立て(アイコン・署名)→
`macos/installer/Output/AudioOutputControl-<version>-macOS-x86_64.pkg` の生成まで自動で行います。

| 環境変数 | 内容 |
|---|---|
| `VERSION` | バージョン(既定 `1.0.0`) |
| `DEVELOPER_ID_APP` | `Developer ID Application: ...` を指定するとアプリをその証明書で署名(未指定時はアドホック署名) |
| `DEVELOPER_ID_INSTALLER` | `Developer ID Installer: ...` を指定すると .pkg を署名 |

`.app` だけ欲しい場合は `bash macos/scripts/build-app.sh`(出力: `macos/build/AudioOutputControl.app`)。
アイコン(`macos/Resources/AppIcon.png`)は Windows 版と共通の `tools/generate-icon.ps1` で生成しています。

GitHub Actions(`.github/workflows/macos.yml`)でも同じスクリプトで .pkg をビルドし、成果物としてダウンロードできます。

## 使い方

### メニューバー

| 項目 | 動作 |
|---|---|
| メインウィンドウを開く | アプリ一覧のウィンドウを表示(表示中は Dock にも出ます) |
| ウィジェットを表示 | デスクトップウィジェットの表示/非表示 |
| ウィジェットを最前面に表示 | 既定ON。OFF で壁紙の直上(他のウィンドウの背面)に表示 |
| ログイン時に起動(ウィジェット モード) | LaunchAgent の登録/解除 |
| 終了 | アプリを終了(アプリ毎の出力先・音量は元に戻ります) |

### メインウィンドウ / ウィジェット

- 上部: 既定の出力デバイスの切替とマスター音量
- アプリ毎: 出力先ドロップダウン(「既定のデバイス」= システム既定に追従)、音量スライダー、ミュート、ピン留め
- 2秒間隔で自動更新
- ウィジェットはヘッダーをドラッグして移動でき、位置・表示状態は記憶されます
- ピン留めしたアプリがあれば、ウィジェットにはピン留めしたアプリのみ表示。
  ない場合は「再生中」または「出力先・音量を変更済み」のアプリを表示(ウィジェットは最大10件)
- 同じアプリの補助プロセス(Chrome のオーディオサービス、Safari の WebKit プロセス等)は1つのアプリにまとめて表示します

### CLI(Stream Deck・ショートカット・スクリプト)

```text
audio-output-control list                         音声アプリ一覧(音量/ミュート/出力先)
audio-output-control devices                      出力デバイス一覧(* = 既定)
audio-output-control set-volume <app> <v>         v = 0-100、+n / -n で相対変更
audio-output-control mute|unmute|toggle-mute <app>
audio-output-control set-device <app> <device>    アプリの出力先を変更(デバイス名の部分一致)
audio-output-control set-device <app> default     アプリをシステム既定に戻す
audio-output-control cycle-device <app>           既定 → デバイス1 → デバイス2 → … と巡回
audio-output-control set-default-device <device>  システム既定の出力デバイスを変更
audio-output-control set-master-volume <v>        既定デバイスの音量(0-100 / +n / -n)
```

`<app>` はアプリ名・バンドルID・実行ファイル名の部分一致(大文字小文字無視)。例: `chrome`, `spotify`, `com.apple.music`

アプリ毎の操作は起動中のアプリ本体が行うため、CLI は起動中のアプリに命令を送ります
(未起動ならバックグラウンドで自動起動します)。

### URL スキーム(Stream Deck の「Webサイト」アクション向け)

CLI と同じコマンドを URL でも実行できます。`audiooutputcontrol://<コマンド>/<引数>/<引数>`

| ボタン | URL |
|---|---|
| Spotify ミュート切替 | `audiooutputcontrol://toggle-mute/spotify` |
| Chrome の出力先を巡回 | `audiooutputcontrol://cycle-device/chrome` |
| Music をヘッドセットへ | `audiooutputcontrol://set-device/music/AirPods` |
| Spotify 音量 +10 | `audiooutputcontrol://set-volume/spotify/+10` |
| 既定デバイスを外部スピーカーへ | `audiooutputcontrol://set-default-device/External%20Speakers` |

Stream Deck アプリで「システム」→「Webサイト」アクションを割り当て、URL に上記を入力します
(「バックグラウンドでGET要求」はOFFのまま)。スペースは `%20` で書きます。
シェルコマンドを実行できるプラグインやショートカット.app からは `audio-output-control ...` を直接呼べます。

## 注意事項・既知の制限

- 出力先・音量を変更したアプリは、Audio Output Control の終了とともに元の状態(既定デバイス・100%)に戻ります。
  再起動すると保存済みの設定が自動で再適用されます
- 一覧に出るのは Core Audio に接続している(音声を使った)プロセスのみです
- 対象アプリの音声は一度本アプリを経由するため、ごくわずかに遅延が増えます
- 多チャンネルのオーディオインターフェースでは、デバイスの「ステレオ用チャンネル」(Audio MIDI 設定)に出力します
- 許可ダイアログを拒否した状態で音量/出力先を変えると、そのアプリが無音になることがあります。
  その場合は許可を与えるか、そのアプリを「既定のデバイス・100%・ミュート解除」に戻してください

## 構成

| パス | 内容 |
|---|---|
| `Sources/AudioOutputControl/CoreAudio/AudioObject.swift` | Core Audio プロパティ読み書きヘルパー |
| `Sources/AudioOutputControl/CoreAudio/OutputDevices.swift` | 出力デバイス列挙・既定デバイス・マスター音量 |
| `Sources/AudioOutputControl/CoreAudio/AudioProcesses.swift` | 音声プロセス列挙とアプリ単位のグループ化 |
| `Sources/AudioOutputControl/CoreAudio/ProcessTapRoute.swift` | Process Tap + 集約デバイスによる出力先/音量制御 |
| `Sources/AudioOutputControl/AudioController.swift` | 共有状態・ルール適用・2秒ポーリング |
| `Sources/AudioOutputControl/Control/` | CLI コマンド、CLI ⇔ アプリ間 IPC(CFMessagePort) |
| `Sources/AudioOutputControl/UI/` | メニューバー、メインウィンドウ、ウィジェット(SwiftUI) |
| `Sources/AudioOutputControl/Settings.swift` | 設定の永続化 |
| `Resources/` | Info.plist、アイコン、ローカライズ |
| `scripts/` | `.app` / `.pkg` ビルド、アンインストーラー |
| `installer/` | productbuild 用の distribution・インストーラースクリプト・日英リソース |

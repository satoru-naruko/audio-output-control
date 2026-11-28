# Audio Output Control

Windowsでアプリケーション毎に **音声の出力先デバイス** と **音量** を制御するツールです。
GUI(ダークテーマのモダンUI)と、StreamDeckなどから呼び出せるCLIの両方を備えています。

- アプリ毎の出力先切替(Windows設定「アプリの音量とデバイスの設定」と同じ仕組み)
- アプリ毎の音量・ミュート(音量ミキサーと同じ `ISimpleAudioVolume`)
- 既定の出力デバイスの切替・マスター音量
- デスクトップウィジェット(壁紙の直上に常駐するコンパクト表示)+ タスクトレイ常駐
- 単一のexeがGUI・ウィジェット・CLIを兼用(引数なし=GUI、`--widget`=ウィジェット、その他引数=CLI)

対応OS: Windows 10 1803 以降 / Windows 11(.NET Framework 4.8 — OS標準搭載)

**macOS 版**(macOS 14.4 以降 / Intel Mac、.pkg インストーラー)もあります → [macos/README.md](macos/README.md)

## インストール

[Releases](https://github.com/satoru-naruko/audio-output-control/releases) から
`AudioOutputControl-Setup-<version>.exe` をダウンロードして実行します。

- **日本語 / English** の2言語対応(Windowsの表示言語に合わせて自動選択)
- インストール先: 全ユーザー(Program Files、要管理者権限)または
  現在のユーザーのみ(`%LocalAppData%\Programs`、管理者権限不要)を選択可能
- スタートメニューに「Audio Output Control」と「Audio Output Control(ウィジェット)」を登録
- オプション:
  - デスクトップアイコンの作成
  - **Windows サインイン時に自動起動(ウィジェットモード)** — 既定でON。
    レジストリ `HKCU\...\Run` に登録され、アンインストール時に削除されます
- 「設定 → アプリ → インストールされているアプリ」(アプリと機能)からアンインストール可能

設定ファイル(`%APPDATA%\AudioOutputControl\settings.json`)はアンインストール後も残ります。
不要な場合は手動で削除してください。

### インストーラーのビルド

無償の [Inno Setup 6](https://jrsoftware.org/isinfo.php)(`winget install JRSoftware.InnoSetup`)を使用します:

```bash
powershell -ExecutionPolicy Bypass -File installer\build-installer.ps1
```

アプリのReleaseビルド → `installer\Output\AudioOutputControl-Setup-<version>.exe` の生成まで自動で行います。
アプリアイコン(`AudioOutputControl\Assets\app.ico`)は `tools\generate-icon.ps1` で生成しています。

## ビルド

Visual Studio 2022 で `AudioOutputControl.sln` を開いてビルドするか、コマンドラインで:

```bash
dotnet build AudioOutputControl.sln -c Release
```

出力: `AudioOutputControl\bin\Release\net48\AudioOutputControl.exe`
(VS2026へ移行しても同じslnがそのまま開けます)

## GUI

`AudioOutputControl.exe` をそのまま起動します。

- 上部カード: 既定の出力デバイスの切替とマスター音量
- アプリカード: 音声セッションを持つアプリ毎に
  - 出力先ドロップダウン(「既定のデバイス」= システム既定に追従)
  - 音量スライダー / ミュートボタン
- 2秒間隔で自動更新(手動更新ボタンあり)
- 起動するとタスクトレイに常駐します。ウィンドウを閉じてもトレイに残り、
  トレイアイコンのダブルクリックで再表示できます

### タスクトレイメニュー

| 項目 | 動作 |
|---|---|
| メインウィンドウを開く | 通常のアプリウィンドウを表示(ダブルクリックでも可) |
| ウィジェットを表示 | デスクトップウィジェットの表示/非表示(チェックで状態表示) |
| ウィジェットを最前面に表示 | 常に他のウィンドウの上に表示(既定ON。OFFで壁紙直上の最背面) |
| ウィジェットをデスクトップに固定(Win+D対応) | 壁紙レイヤーへの貼り付けのON/OFF(下記参照。最前面表示とは排他) |
| 最小化(トレイへ格納) | すべてのウィンドウを隠してトレイのみにする |
| 終了 | アプリを完全に終了 |

## デスクトップウィジェット

`AudioOutputControl.exe --widget` で起動するか、トレイメニューの「ウィジェットを表示」で表示します。

- 枠なしのコンパクトUI(既定デバイス切替+マスター音量+アプリ毎の音量/ミュート/出力先)
- 既定では常に他のウィンドウの**最前面**に表示されます。
  トレイメニューの「ウィジェットを最前面に表示」をOFFにすると、
  他のウィンドウの背面(壁紙の直上)に貼り付くRainmeter風の動作になります
  (設定 `settings.json` の `WidgetTopmost` に保存)。
  Alt+Tab やタスクバーにはどちらのモードでも表示されません
- ヘッダー部分のドラッグで移動でき、位置は記憶されます
  (設定は `%APPDATA%\AudioOutputControl\settings.json`)
- ヘッダー右の「開く」ボタンでメインウィンドウ、「−」ボタンでウィジェットを非表示
- 表示状態は記憶され、次回起動時に復元されます

### アプリのピン留め(ウィジェットの表示絞り込み)

メインウィンドウのアプリカードにあるピンボタンでアプリをピン留めできます。

- **1つでもピン留めすると**、ウィジェットにはピン留めしたアプリのみ表示されます
- ピン留めが1つもない場合は、従来どおりすべての音声アプリを表示します
- ピン留めはプロセス名単位で `settings.json` に保存され、アプリを再起動しても維持されます

### デスクトップに固定(Win+D対応)

既定では「デスクトップの表示」(Win+D)でウィジェットも一時的に隠れます。
トレイメニューの「**ウィジェットをデスクトップに固定(Win+D対応)**」をONにすると、
ウィジェットを壁紙レイヤー(WorkerW)に貼り付けて Win+D でも隠れないようにします
(Rainmeterと同じ方式。設定 `settings.json` の `AttachToDesktop` に保存)。
最前面表示とは排他で、こちらをONにすると「ウィジェットを最前面に表示」は自動的にOFFになります。

注意(オプトインの理由):

- Windowsの非公開の仕組みを利用するため、モニタのDPI・接続構成の変更時に
  表示位置やスケーリングが乱れることがあります(その場合は一度OFF→ONするか、ウィジェットを表示し直してください)
- Explorer の再起動時にウィジェットが消えることがあります。
  トレイメニューの「ウィジェットを表示」で再表示できます

### スタートアップ登録(ログイン時にウィジェットを自動表示)

インストーラーを使った場合は、インストール時の
「**Windows サインイン時に自動的に起動する(ウィジェット モード)**」オプションで登録できます(既定でON)。

手動(ポータブル利用)の場合:

1. `Win + R` → `shell:startup` でスタートアップフォルダを開く
2. `AudioOutputControl.exe` のショートカットを作成し、
   プロパティ → リンク先の末尾に ` --widget` を追加


## CLI(StreamDeck連携)

```text
AudioOutputControl.exe list                         音声アプリ一覧(音量/ミュート/出力先)
AudioOutputControl.exe devices                      出力デバイス一覧(* = 既定)
AudioOutputControl.exe set-volume <app> <v>         v = 0-100、+n / -n で相対変更
AudioOutputControl.exe mute|unmute|toggle-mute <app>
AudioOutputControl.exe set-device <app> <device>    アプリの出力先を変更(デバイス名の部分一致)
AudioOutputControl.exe set-device <app> default     アプリをシステム既定に戻す
AudioOutputControl.exe cycle-device <app>           既定 → デバイス1 → デバイス2 → … と巡回
AudioOutputControl.exe set-default-device <device>  システム既定の出力デバイスを変更
AudioOutputControl.exe set-master-volume <v>        既定デバイスの音量(0-100 / +n / -n)
```

`<app>` はプロセス名の部分一致(大文字小文字無視)。例: `chrome`, `spotify`, `StreetFighter6`

### StreamDeckでの設定

1. StreamDeckアプリでボタンに **「システム」→「開く」** アクションを割り当てる
2. 「アプリ/ファイル」に以下のように引数付きで指定:

```text
C:\Tools\audio-output-control\AudioOutputControl\bin\Release\net48\AudioOutputControl.exe toggle-mute chrome
```

ボタン例:

| ボタン | 引数 |
|---|---|
| スト6をヘッドセットへ | `set-device StreetFighter6 INZONE` |
| スト6をスピーカーへ | `set-device StreetFighter6 Realtek` |
| Chromeの出力先を巡回 | `cycle-device chrome` |
| Spotify音量+10 | `set-volume spotify +10` |
| Discordミュート切替 | `toggle-mute discord` |
| 既定デバイスをヘッドセットへ | `set-default-device INZONE` |

exeはウィンドウを出さずに即実行・終了するため、StreamDeckからの連打にも向きます。

## 注意事項・既知の制限

- 出力先の切替には Windows の内部API(`AudioPolicyConfig`)を使用しています。
  Windows設定 → システム → サウンド → 「音量ミキサー」に表示される割り当てと同じもので、
  設定はWindows側に永続化されます(EarTrumpet等と同じ手法)。
- 一部のアプリは再生ストリームを開き直すまで切替が反映されないことがあります
  (その場合はアプリ内で再生を一時停止→再開)。
- 排他モード(WASAPI exclusive)で再生中のアプリは対象外です。
- 管理者権限で動作しているアプリを操作するには、本ツールも管理者で起動してください。
- アプリ一覧には「音声セッションを持っている」アプリのみ表示されます。
  一度も音を鳴らしていないアプリは表示されません。

## macOS 版

`macos/` 以下に Swift/SwiftUI で実装した macOS 版があります(Intel Mac / macOS 14.4 以降)。
メニューバー常駐・デスクトップウィジェット・同じコマンド体系の CLI と URL スキーム(Stream Deck 連携)を備え、
`.pkg` インストーラー(日英2言語、ログイン時自動起動オプション付き)でインストールします。

```bash
bash macos/scripts/build-pkg.sh   # Intel Mac 上で実行
```

詳細・Windows版との違い(Process Tap による実装、権限など)は [macos/README.md](macos/README.md) を参照してください。

## 構成

| パス | 内容 |
|---|---|
| `Audio/CoreAudioInterop.cs` | Core Audio (MMDevice / WASAPI) COM相互運用定義 |
| `Audio/AudioPolicyConfigService.cs` | アプリ毎の出力先ルーティング(内部API) |
| `Audio/AudioService.cs` | デバイス/セッション列挙、音量・ルーティング操作 |
| `Cli/CommandLine.cs` | StreamDeck向けCLI |
| `ViewModels.cs` / `MainWindow.xaml` | WPF UI(ダークテーマ) |
| `WidgetWindow.xaml` | デスクトップウィジェット(壁紙直上に常駐) |
| `DesktopAttachment.cs` | 壁紙レイヤー(WorkerW)への貼り付け(Win+D対応) |
| `AppSession.cs` | メイン/ウィジェット共有のViewModelと自動更新 |
| `Settings.cs` | 設定の永続化(ウィジェット位置・表示状態・ピン留め・デスクトップ固定) |
| `App.xaml.cs` | 起動モード分岐・タスクトレイ・単一インスタンス |

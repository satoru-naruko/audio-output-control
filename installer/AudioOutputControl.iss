; Inno Setup script for AudioOutputControl.
; Build with: ISCC.exe installer\AudioOutputControl.iss
; (or run installer\build-installer.ps1, which builds the app first)

#define MyAppName "Audio Output Control"
#define MyAppVersion "1.0.0"
#define MyAppPublisher "satoru-naruko"
#define MyAppURL "https://github.com/satoru-naruko/audio-output-control"
#define MyAppExeName "AudioOutputControl.exe"
#define MyBuildDir "..\AudioOutputControl\bin\Release\net48"

[Setup]
; Do not change AppId between releases: it identifies the app for upgrades.
AppId={{8B2F1C64-52A3-4E19-9D0E-A7C3B65F2E41}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}/issues
AppUpdatesURL={#MyAppURL}/releases
DefaultDirName={autopf}\AudioOutputControl
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
; Let the user choose between "install for all users" (admin) and
; "install for me only" (no admin needed, goes to %LocalAppData%\Programs).
PrivilegesRequired=admin
PrivilegesRequiredOverridesAllowed=dialog
OutputDir=Output
OutputBaseFilename=AudioOutputControl-Setup-{#MyAppVersion}
SetupIconFile=..\AudioOutputControl\Assets\app.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
; The app holds this mutex while running; setup/uninstall will ask the user
; to close it first instead of failing on locked files.
AppMutex=AudioOutputControl.SingleInstance
; The HKCU Run entry below is intentionally per-user even in admin mode.
UsedUserAreasWarning=no
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "japanese"; MessagesFile: "compiler:Languages\Japanese.isl"

[CustomMessages]
english.StartupTask=Start automatically when I sign in to Windows (widget mode)
japanese.StartupTask=Windows サインイン時に自動的に起動する(ウィジェット モード)
english.AutoStartGroup=Startup:
japanese.AutoStartGroup=スタートアップ:
english.WidgetShortcut={#MyAppName} (Widget)
japanese.WidgetShortcut={#MyAppName}(ウィジェット)

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked
Name: "startup"; Description: "{cm:StartupTask}"; GroupDescription: "{cm:AutoStartGroup}"

[Files]
Source: "{#MyBuildDir}\{#MyAppExeName}"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#MyBuildDir}\*.config"; DestDir: "{app}"; Flags: ignoreversion skipifsourcedoesntexist
Source: "..\README.md"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autoprograms}\{cm:WidgetShortcut}"; Filename: "{app}\{#MyAppExeName}"; Parameters: "--widget"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Registry]
; Auto-start at sign-in (widget mode). Written to the installing user's HKCU
; and removed on uninstall.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; \
    ValueType: string; ValueName: "AudioOutputControl"; \
    ValueData: """{app}\{#MyAppExeName}"" --widget"; \
    Flags: uninsdeletevalue; Tasks: startup

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#MyAppName}}"; Flags: nowait postinstall skipifsilent

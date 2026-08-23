# Builds the app (Release) and compiles the installer with Inno Setup.
# Usage: powershell -ExecutionPolicy Bypass -File installer\build-installer.ps1
# Requires: .NET SDK (or Visual Studio 2022) and Inno Setup 6
#           (winget install JRSoftware.InnoSetup)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot

# Regenerate the app icon if it is missing.
$icon = Join-Path $repoRoot 'AudioOutputControl\Assets\app.ico'
if (-not (Test-Path $icon)) {
    & powershell -ExecutionPolicy Bypass -File (Join-Path $repoRoot 'tools\generate-icon.ps1')
    if ($LASTEXITCODE -ne 0) { throw 'Icon generation failed.' }
}

# 1. Build the application (Release).
Write-Host '=== Building AudioOutputControl (Release) ===' -ForegroundColor Cyan
& dotnet build (Join-Path $repoRoot 'AudioOutputControl.sln') -c Release
if ($LASTEXITCODE -ne 0) { throw 'Application build failed.' }

# 2. Locate ISCC.exe.
$isccCandidates = @(
    "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
    "$env:ProgramFiles\Inno Setup 6\ISCC.exe",
    "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe"
)
$iscc = $isccCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) {
    throw 'Inno Setup 6 not found. Install it with: winget install JRSoftware.InnoSetup'
}

# 3. Compile the installer.
Write-Host '=== Compiling installer ===' -ForegroundColor Cyan
& $iscc (Join-Path $PSScriptRoot 'AudioOutputControl.iss')
if ($LASTEXITCODE -ne 0) { throw 'Installer compilation failed.' }

$setup = Get-ChildItem (Join-Path $PSScriptRoot 'Output\AudioOutputControl-Setup-*.exe') |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
Write-Host "=== Done: $($setup.FullName) ===" -ForegroundColor Green

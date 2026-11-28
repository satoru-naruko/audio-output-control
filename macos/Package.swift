// swift-tools-version:5.9
// macOS port of AudioOutputControl (Intel / x86_64).
// Build the .app with scripts/build-app.sh, the installer with scripts/build-pkg.sh.
import PackageDescription

let package = Package(
    name: "AudioOutputControl",
    platforms: [
        // Per-app routing/volume uses Core Audio process taps (macOS 14.2+);
        // 14.4 is where the audio-capture permission flow became reliable.
        .macOS("14.4"),
    ],
    targets: [
        .executableTarget(
            name: "AudioOutputControl",
            path: "Sources/AudioOutputControl",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("SwiftUI"),
            ]
        ),
    ]
)

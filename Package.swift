// swift-tools-version: 6.0

import PackageDescription

let package = Package(
  name: "MicMute",
  platforms: [
    .macOS(.v15)
  ],
  products: [
    .library(name: "MicMuteCore", targets: ["MicMuteCore"]),
    .executable(name: "MicMute", targets: ["MicMute"]),
    .executable(name: "micmute-probe", targets: ["MicMuteProbe"]),
  ],
  targets: [
    .target(
      name: "MicMuteCore",
      linkerSettings: [
        .linkedFramework("Carbon"),
        .linkedFramework("CoreAudio"),
        .linkedFramework("CoreGraphics"),
        .linkedFramework("ServiceManagement"),
      ]
    ),
    .executableTarget(
      name: "MicMute",
      dependencies: ["MicMuteCore"],
      exclude: ["Resources"],
      linkerSettings: [
        .linkedFramework("AppKit"),
        .linkedFramework("SwiftUI"),
      ]
    ),
    .executableTarget(
      name: "MicMuteProbe",
      dependencies: ["MicMuteCore"]
    ),
    .testTarget(
      name: "MicMuteCoreTests",
      dependencies: ["MicMuteCore"]
    ),
    .testTarget(
      name: "MicMuteAppTests",
      dependencies: ["MicMute", "MicMuteCore"]
    ),
  ]
)

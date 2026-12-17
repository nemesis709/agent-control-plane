// swift-tools-version:5.9
import PackageDescription

let package = Package(
  name: "acp-native",
  platforms: [.macOS(.v13)],
  targets: [
    .executableTarget(name: "tartarus-hid", path: "Sources/tartarus-hid"),
    .executableTarget(name: "tartarus-control", path: "Sources/tartarus-control"),
    // The keypad helper that replaces the Hammerspoon modules (scripts/keypad-native.sh).
    .executableTarget(name: "acp-keypad", path: "Sources/acp-keypad"),
  ]
)

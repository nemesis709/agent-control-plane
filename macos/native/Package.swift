// swift-tools-version:5.9
import PackageDescription

let package = Package(
  name: "acp-native",
  platforms: [.macOS(.v13)],
  targets: [
    .executableTarget(name: "tartarus-hid", path: "Sources/tartarus-hid"),
    .executableTarget(name: "tartarus-control", path: "Sources/tartarus-control"),
    // Decisions of the Orca provider without AppKit, HID or processes.
    .target(name: "KeypadCore", path: "Sources/KeypadCore"),
    .testTarget(name: "KeypadCoreTests", dependencies: ["KeypadCore"], path: "Tests/KeypadCoreTests"),
    // The keypad helper that replaces the Hammerspoon modules (scripts/keypad-native.sh).
    .executableTarget(name: "acp-keypad", dependencies: ["KeypadCore"], path: "Sources/acp-keypad"),
  ]
)

// swift-tools-version:5.9
import PackageDescription

let package = Package(
  name: "acp-native",
  platforms: [.macOS(.v13)],
  targets: [
    .executableTarget(name: "tartarus-hid", path: "Sources/tartarus-hid"),
  ]
)

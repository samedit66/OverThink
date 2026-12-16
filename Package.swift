// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "OverThink",
  defaultLocalization: "en",
  platforms: [.macOS(.v26)],
  products: [
    .library(name: "OverThinkCore", targets: ["OverThinkCore"]),
    .executable(name: "overthink", targets: ["overthink"]),
    .executable(name: "OverThinkMac", targets: ["OverThinkMac"]),
  ],
  targets: [
    .target(name: "OverThinkCore"),
    .executableTarget(
      name: "overthink", dependencies: ["OverThinkCore"], resources: [.copy("ot.schema.json")]),
    .executableTarget(
      name: "OverThinkMac", dependencies: ["OverThinkCore"], resources: [.process("Resources")]),
    .testTarget(name: "OverThinkCoreTests", dependencies: ["OverThinkCore"]),
  ]
)

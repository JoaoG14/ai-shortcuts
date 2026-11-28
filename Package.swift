// swift-tools-version: 5.10
import PackageDescription

let package = Package(
  name: "Ditto",
  platforms: [.macOS(.v14)],
  targets: [
    .executableTarget(name: "Ditto", resources: [.copy("Marks")]),
    .testTarget(name: "DittoTests", dependencies: ["Ditto"]),
  ]
)

// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "GameCore",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [.library(name: "GameCore", targets: ["GameCore"])],
  targets: [
    .target(name: "GameCore"),
    .testTarget(name: "GameCoreTests", dependencies: ["GameCore"]),
  ]
)
for target in package.targets {
  target.swiftSettings = [.treatAllWarnings(as: .error)]
}

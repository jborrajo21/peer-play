// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "PeerKit",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [.library(name: "PeerKit", targets: ["PeerKit"])],
  dependencies: [.package(path: "../GameCore")],
  targets: [
    .target(name: "PeerKit", dependencies: ["GameCore"]),
    .testTarget(name: "PeerKitTests", dependencies: ["PeerKit", "GameCore"]),
  ]
)
for target in package.targets {
  target.swiftSettings = [.treatAllWarnings(as: .error)]
}

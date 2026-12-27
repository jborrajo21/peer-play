// swift-tools-version: 6.2
import PackageDescription

// One rules target per game, each depending only on GameCore.
let games = [
  "Battleships", "Checkers", "Chess", "LiarsDice", "CrazyEights", "Poker", "AirHockey", "TiltMaze",
  "Reactor", "PingPong",
]

let package = Package(
  name: "GameCore",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [.library(name: "GameCore", targets: ["GameCore"] + games.map { "\($0)Rules" })],
  targets: [
    .target(name: "GameCore"),
    .testTarget(name: "GameCoreTests", dependencies: ["GameCore"]),
  ]
    + games.flatMap { game -> [Target] in
      [
        .target(name: "\(game)Rules", dependencies: ["GameCore"]),
        .testTarget(
          name: "\(game)RulesTests", dependencies: ["GameCore", .target(name: "\(game)Rules")]),
      ]
    }
)
for target in package.targets {
  target.swiftSettings = [.treatAllWarnings(as: .error)]
  // The game review looks at millions of positions, which takes minutes without this in the
  // debug builds that Xcode puts on a phone.
  if target.name == "ChessRules" {
    target.swiftSettings?.append(.unsafeFlags(["-O"], .when(configuration: .debug)))
  }
}

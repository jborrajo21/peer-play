// swift-tools-version: 6.2
import PackageDescription

// One rules target per game, each depending only on GameCore.
let games = [
  "Battleships", "Checkers", "Chess", "LiarsDice", "CrazyEights", "Poker", "AirHockey", "TiltMaze",
  "Reactor", "PingPong", "Blackjack", "Scopa", "ConnectFour", "Wavelength", "Pool", "Dominoes",
  "DotsAndBoxes",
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
  // The game review and the computer look at very many positions, which takes far too long
  // without this in the debug builds that Xcode puts on a phone.
  let slow = [
    "GameCore", "ChessRules", "CheckersRules", "PokerRules", "BlackjackRules", "ScopaRules",
    "ConnectFourRules", "PoolRules", "DominoesRules", "DotsAndBoxesRules",
  ]
  if slow.contains(target.name) {
    target.swiftSettings?.append(.unsafeFlags(["-O"], .when(configuration: .debug)))
  }
}

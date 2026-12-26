import Testing

@testable import GameCore

private enum StillRules: GameRules {
  static func initial(seed: UInt64, firstPlayer: Player) -> Int { 0 }
  static func apply(_ move: Int, by player: Player, to state: inout Int) throws { state += move }
  static func view(of state: Int, for player: Player) -> Int { state }
  static func outcome(of state: Int) -> Outcome? { nil }
}

@Test func timeChangesNothingUnlessAGameSaysSo() {
  var state = StillRules.initial(seed: 1, firstPlayer: .host)
  #expect(!StillRules.advance(&state, by: .seconds(1), freshSeed: { 0 }))
  #expect(state == 0)
}

@Test func playersAreOpposites() {
  #expect(Player.host.other == .guest)
  #expect(Player.guest.other == .host)
}

import Foundation
import GameCore
import Testing

@testable import WavelengthRules

private typealias Rules = WavelengthRules

private func started(seed: UInt64 = 1, guide: Player = .host) -> Rules.State {
  var state = Rules.initial(seed: 0, firstPlayer: guide)
  #expect(Rules.advance(&state, by: .zero) { seed })
  return state
}

private func expectRefused(_ move: Rules.Move, by player: Player, in state: Rules.State) {
  var copy = state
  #expect(throws: MoveError.self) { try Rules.apply(move, by: player, to: &copy) }
  #expect(copy == state)
}

@Test("S24-01: the closer the needle is to the target, the more points")
func scoring() {
  let target = Place(50)
  for (distance, points) in [
    (0, 4), (3, 4), (4, 3), (9, 3), (10, 2), (15, 2), (16, 0), (50, 0),
  ] {
    #expect(Rules.points(for: Place(50 + distance), target: target) == points)
    #expect(Rules.points(for: Place(50 - distance), target: target) == points)
  }
  #expect(Place(-5).value == 0 && Place(200).value == 100)
}

@Test("S24-01: all scales are different, and none is longer than a phone is wide")
func scales() {
  #expect(Scale.all.count == 60)
  #expect(Set(Scale.all.map(\.left)).count == 60 && Set(Scale.all.map(\.right)).count == 60)
  #expect(Scale.all.allSatisfy { $0.left != $0.right && max($0.left.count, $0.right.count) <= 18 })
}

@Test("S24-02: the guide picks a scale, the other player guesses once, and then both go on")
func aRound() throws {
  var state = started(guide: .guest)
  let (first, second) = (state.choices[0], state.choices[1])
  let other = try #require(Scale.all.first { !state.choices.contains($0) })
  expectRefused(.choose(first), by: .host, in: state)
  expectRefused(.choose(other), by: .guest, in: state)
  for player in Player.pair {
    expectRefused(.guess(Place(1)), by: player, in: state)
    expectRefused(.nextRound, by: player, in: state)
  }
  try Rules.apply(.choose(second), by: .guest, to: &state)
  expectRefused(.choose(first), by: .guest, in: state)
  expectRefused(.guess(state.target), by: .guest, in: state)
  try Rules.apply(.guess(state.target), by: .host, to: &state)
  #expect(state.points == 4)
  expectRefused(.guess(Place(1)), by: .host, in: state)

  try Rules.apply(.nextRound, by: .host, to: &state)
  expectRefused(.nextRound, by: .host, in: state)
  #expect(!Rules.advance(&state, by: .seconds(1)) { 2 })
  #expect(Rules.view(of: state, for: .host).isReady && !Rules.view(of: state, for: .guest).isReady)
  try Rules.apply(.nextRound, by: .guest, to: &state)
  #expect(Rules.advance(&state, by: .zero) { 2 })
  // Players take turns, and no scale comes twice.
  #expect(state.round == 2 && state.guide == .host && state.points == 4 && state.guess == nil)
  #expect(Set(state.used).count == 4)
}

@Test("S24-03: the target and the seed never reach the player who guesses")
func leaks() throws {
  func encoded(_ state: Rules.State, for player: Player) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    return try encoder.encode(Rules.view(of: state, for: player))
  }
  for seed in 0..<200 {
    var state = started(seed: UInt64(seed))
    #expect((15...85).contains(state.target.value))
    #expect(Rules.view(of: state, for: .host).target == nil)
    #expect(Rules.view(of: state, for: .guest).choices.isEmpty)
    try Rules.apply(.choose(state.choices[0]), by: .host, to: &state)
    #expect(Rules.view(of: state, for: .host).target == state.target)
    var other = state
    other.target = Place(state.target.value == 40 ? 60 : 40)
    #expect(try encoded(state, for: .guest) == encoded(other, for: .guest))
    #expect(try encoded(state, for: .host) != encoded(other, for: .host))
    try Rules.apply(.guess(Place(50)), by: .guest, to: &state)
    #expect(Rules.view(of: state, for: .guest).target == state.target)
  }
}

@Test("S24-04: 2,000 random seeded matches finish after eight rounds, with the right result")
func randomMatches() throws {
  var results: [Outcome] = []
  for seed in 0..<2_000 {
    var generator = SplitMix64(seed: UInt64(seed))
    var state = Rules.initial(seed: 0, firstPlayer: .host)
    var total = 0
    #expect(Rules.isPossible(state))
    for round in 1...Rules.roundCount {
      #expect(Rules.outcome(of: state) == nil)
      #expect(Rules.advance(&state, by: .zero) { generator.next() })
      #expect(state.round == round && Rules.isPossible(state))
      try Rules.apply(
        .choose(state.choices[generator.next(below: 2)]), by: state.guide, to: &state)
      let guess = Place(state.target.value + generator.next(below: 41) - 20)
      try Rules.apply(.guess(guess), by: state.guide.other, to: &state)
      total += Rules.points(for: guess, target: state.target)
      #expect(state.points == total && Rules.isPossible(state))
      let data = try JSONEncoder().encode(state)
      #expect(try JSONDecoder().decode(Rules.State.self, from: data) == state)
      guard round < Rules.roundCount else { break }
      for player in Player.pair { try Rules.apply(.nextRound, by: player, to: &state) }
    }
    let outcome = try #require(Rules.outcome(of: state))
    #expect(outcome == (total >= 18 ? .teamWin : .teamLoss))
    expectRefused(.nextRound, by: .host, in: state)
    #expect(!Rules.advance(&state, by: .seconds(9)) { 1 })
    results.append(outcome)
  }
  #expect(Set(results.map { $0 == .teamWin }).count == 2)
}

@Test("S24-04: damaged places, scales and saved games are refused")
func damaged() throws {
  for text in ["-1", "101", "9223372036854775807", "\"a\""] {
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode(Place.self, from: Data(text.utf8))
    }
  }
  for text in ["-1", "60"] {
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode(Scale.self, from: Data(text.utf8))
    }
  }
  var state = started()
  try Rules.apply(.choose(state.choices[0]), by: .host, to: &state)
  func expectImpossible(_ change: (inout Rules.State) -> Void) {
    var wrong = state
    change(&wrong)
    #expect(!Rules.isPossible(wrong))
  }
  #expect(Rules.isPossible(state))
  expectImpossible { $0.round = 0 }
  expectImpossible { $0.round = 9 }
  expectImpossible { $0.round = .max }
  expectImpossible { $0.earlierPoints = 5 }
  expectImpossible { $0.used = [] }
  expectImpossible { $0.choices = [] }
  expectImpossible { $0.scale = Scale.all.first { !state.choices.contains($0) } }
  expectImpossible { $0.ready = [.host] }
  expectImpossible { ($0.scale, $0.guess) = (nil, Place(3)) }
}

// MARK: More than two

@Test("S32-01: the next player sets the needle, and the guide goes round the table")
func table() throws {
  var state = Rules.initial(seed: 0, firstPlayer: .third, players: 4)
  var guides: [Player] = []
  for round in 1...8 {
    #expect(Rules.advance(&state, by: .zero) { UInt64(round) })
    let (guide, guesser) = (state.guide, state.guesser)
    guides.append(guide)
    #expect(guesser == state.players.next(after: guide))
    for player in state.players where player != guide {
      expectRefused(.choose(state.choices[0]), by: player, in: state)
      #expect(Rules.view(of: state, for: player).choices.isEmpty)
    }
    try Rules.apply(.choose(state.choices[0]), by: guide, to: &state)
    // The target stays hidden from everyone who could talk about it.
    var other = state
    other.target = Place(state.target.value == 40 ? 60 : 40)
    for player in state.players where player != guide {
      #expect(Rules.view(of: state, for: player) == Rules.view(of: other, for: player))
    }
    for player in state.players where player != guesser {
      expectRefused(.guess(Place(1)), by: player, in: state)
    }
    try Rules.apply(.guess(state.target), by: guesser, to: &state)
    #expect(state.players.allSatisfy { Rules.view(of: state, for: $0).target == state.target })
    guard round < 8 else { break }
    for player in state.players {
      #expect(!Rules.advance(&state, by: .zero) { 1 })
      try Rules.apply(.nextRound, by: player, to: &state)
    }
  }
  #expect(guides == [.third, .fourth, .host, .guest, .third, .fourth, .host, .guest])
  #expect(Rules.outcome(of: state) == .teamWin && state.points == 32)
}

@Test("S32-02: random matches of 3 and 4 finish after as many rounds for each guide")
func randomTables() throws {
  var results: [[Outcome]] = [[], []]
  for seed in 0..<2_000 {
    var generator = SplitMix64(seed: UInt64(seed))
    let players = Player.table(of: 3 + seed % 2)
    var state = Rules.initial(
      seed: 0, firstPlayer: players[generator.next(below: players.count)], players: players.count)
    var (total, guides): (Int, [Player: Int]) = (0, [:])
    #expect(Rules.isPossible(state))
    while Rules.outcome(of: state) == nil {
      #expect(Rules.advance(&state, by: .zero) { generator.next() } && Rules.isPossible(state))
      guides[state.guide, default: 0] += 1
      try Rules.apply(.choose(state.choices[0]), by: state.guide, to: &state)
      let guess = Place(state.target.value + generator.next(below: 41) - 20)
      try Rules.apply(.guess(guess), by: state.guesser, to: &state)
      total += Rules.points(for: guess, target: state.target)
      #expect(state.points == total && Rules.isPossible(state))
      if Rules.outcome(of: state) == nil {
        for player in players { try Rules.apply(.nextRound, by: player, to: &state) }
      }
    }
    #expect(guides.count == players.count && Set(guides.values).count == 1)
    let outcome = try #require(Rules.outcome(of: state))
    #expect(outcome == (total >= (players.count == 3 ? 20 : 18) ? .teamWin : .teamLoss))
    results[seed % 2].append(outcome)
  }
  #expect(results.allSatisfy { $0.contains(.teamWin) && $0.contains(.teamLoss) })

  var state = Rules.initial(seed: 0, firstPlayer: .host, players: 3)
  _ = Rules.advance(&state, by: .zero) { 1 }
  #expect(Rules.isPossible(state))
  for damage: (inout Rules.State) -> Void in [
    { $0.guide = .fourth }, { $0.players = [.host] }, { $0.players = [.guest, .host, .third] },
    { $0.round = 10 }, { $0.ready = [.fourth] },
  ] {
    var copy = state
    damage(&copy)
    #expect(!Rules.isPossible(copy))
  }
}

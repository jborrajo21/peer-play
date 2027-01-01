import Foundation
import GameCore
import Testing

@testable import DominoesRules

private typealias Rules = DominoesRules
private typealias Tile = DominoesRules.Tile

private func t(_ a: Int, _ b: Int) -> Tile { Tile(a, b) }

/// A round in which only these dominoes matter. The others are in the pile.
private func round(
  _ host: [Tile], _ guest: [Tile], pile: [Tile] = [], played: [Tile] = [],
  scores: [Player: Int] = [.host: 0, .guest: 0], turn: Player = .host
) -> Rules.State {
  var state = Rules.initial(seed: 0, firstPlayer: turn)
  state.deal(Tile.all)
  (state.hands, state.pile, state.scores, state.turn) =
    ([.host: host, .guest: guest], pile, scores, turn)
  for tile in played { state.row.add(tile, at: .right) }
  return state
}

private func expectRefused(_ move: Rules.Move, by player: Player, in state: Rules.State) {
  var copy = state
  #expect(throws: MoveError.self) { try Rules.apply(move, by: player, to: &copy) }
  #expect(copy == state)
}

@Test("S21-01: the set and the deal are right, and dominoes only fit where numbers match")
func placing() throws {
  #expect(Tile.all.count == 28 && Set(Tile.all).count == 28)
  #expect(Tile.all.reduce(0) { $0 + $1.pips } == 168)
  var dealt = Rules.initial(seed: 1, firstPlayer: .guest)
  #expect(Rules.advance(&dealt, by: .zero) { 9 })
  #expect(!Rules.advance(&dealt, by: .zero) { 9 })
  #expect(dealt.hands[.host]?.count == 7 && dealt.hands[.guest]?.count == 7)
  #expect(dealt.pile.count == 14 && dealt.turn == .guest && Rules.isPossible(dealt))

  var state = round([t(3, 5), t(5, 5), t(1, 2)], [t(3, 4), t(5, 6), t(0, 0)], pile: [t(0, 1)])
  expectRefused(.play(t(3, 5), at: .left), by: .host, in: state)  // the first has one place
  expectRefused(.play(t(3, 4), at: .right), by: .host, in: state)  // not in the hand
  expectRefused(.play(t(3, 4), at: .right), by: .guest, in: state)  // out of turn
  expectRefused(.nextRound, by: .host, in: state)
  try Rules.apply(.play(t(3, 5), at: .right), by: .host, to: &state)
  expectRefused(.play(t(5, 6), at: .left), by: .guest, in: state)
  expectRefused(.play(t(0, 0), at: .left), by: .guest, in: state)
  try Rules.apply(.play(t(3, 4), at: .left), by: .guest, to: &state)
  try Rules.apply(.play(t(5, 5), at: .right), by: .host, to: &state)
  #expect(state.row.tiles.map(\.left) == [4, 3, 5] && state.row.tiles.map(\.right) == [3, 5, 5])
  #expect(state.row.start == 1)
  #expect(state.row.number(at: .left) == 4 && state.row.number(at: .right) == 5)
  // Fits at both ends.
  #expect(state.row.ends(for: t(4, 5)) == [.left, .right])
}

@Test("S21-02: drawing and passing are possible only when nothing fits")
func drawing() throws {
  var state = round(
    [t(0, 1), t(6, 6)], [t(2, 2), t(0, 3)], pile: [t(3, 3), t(1, 1), t(0, 0)], played: [t(2, 3)])
  expectRefused(.pass, by: .host, in: state)  // there is still a pile
  try Rules.apply(.draw, by: .host, to: &state)
  try Rules.apply(.draw, by: .host, to: &state)
  #expect(state.steps == [.init(player: .host, action: .drew(2))])
  #expect(state.turn == .host)
  // The next one fits, so it has to be played.
  try Rules.apply(.draw, by: .host, to: &state)
  expectRefused(.draw, by: .host, in: state)
  expectRefused(.pass, by: .host, in: state)
  try Rules.apply(.play(t(3, 3), at: .right), by: .host, to: &state)
  expectRefused(.draw, by: .guest, in: state)

  // An empty pile: whoever is stuck passes.
  var empty = round([t(0, 1)], [t(2, 2), t(0, 4)], played: [t(2, 3)])
  expectRefused(.draw, by: .host, in: empty)
  try Rules.apply(.pass, by: .host, to: &empty)
  #expect(empty.turn == .guest && empty.result == nil)
  #expect(empty.steps == [.init(player: .host, action: .passed)])
}

@Test("S21-03: an empty hand or a blocked row ends the round, with the right points")
func scoring() throws {
  var out = round([t(2, 3)], [t(6, 6), t(0, 4)], pile: [t(5, 5)], played: [t(1, 2)])
  try Rules.apply(.play(t(2, 3), at: .right), by: .host, to: &out)
  #expect(out.result?.winner == .host && out.result?.points == 16)
  #expect(out.scores == [.host: 16, .guest: 0])
  expectRefused(.play(t(0, 4), at: .right), by: .guest, in: out)
  #expect(Rules.view(of: out, for: .host).result?.hands[.guest] == [t(6, 6), t(0, 4)])
  // Both have to be ready for the next round, which the other player starts.
  try Rules.apply(.nextRound, by: .guest, to: &out)
  expectRefused(.nextRound, by: .guest, in: out)
  #expect(!Rules.advance(&out, by: .zero) { 1 })
  try Rules.apply(.nextRound, by: .host, to: &out)
  #expect(Rules.advance(&out, by: .zero) { 1 })
  #expect(out.round == 2 && out.turn == .guest && out.scores[.host] == 16)

  // Nobody can go on: the lighter hand gets the difference.
  var blocked = round([t(2, 6), t(4, 4)], [t(0, 1), t(3, 3)], played: [t(5, 2)])
  try Rules.apply(.play(t(2, 6), at: .left), by: .host, to: &blocked)
  #expect(blocked.result?.winner == .guest && blocked.result?.points == 1)
  #expect(blocked.scores == [.host: 0, .guest: 1])

  var even = round([t(2, 6), t(3, 4)], [t(0, 1), t(3, 3)], played: [t(5, 2)])
  try Rules.apply(.play(t(2, 6), at: .left), by: .host, to: &even)
  #expect(even.result?.winner == nil && even.scores == [.host: 0, .guest: 0])

  // The last domino of the pile can block the round too.
  var last = round([t(3, 4)], [t(0, 1)], pile: [t(0, 0)], played: [t(5, 5)])
  try Rules.apply(.draw, by: .host, to: &last)
  #expect(last.result?.winner == .guest && last.result?.points == 6)

  var match = round([t(2, 3)], [t(6, 6)], played: [t(1, 2)], scores: [.host: 38, .guest: 49])
  try Rules.apply(.play(t(2, 3), at: .right), by: .host, to: &match)
  #expect(Rules.outcome(of: match) == .win(.host))
  expectRefused(.nextRound, by: .host, in: match)
}

/// Any move that is allowed.
private func anyMove(_ view: Rules.PlayerView, _ generator: inout SplitMix64) -> Rules.Move {
  if view.result != nil { return .nextRound }
  return generator.pick(view.plays) ?? (view.pileCount > 0 ? .draw : .pass)
}

@Test("S21-04: 10,000 random seeded matches finish, always with all 28 dominoes")
func randomMatches() throws {
  for seed in 0..<10_000 {
    var generator = SplitMix64(seed: UInt64(seed))
    var state = Rules.initial(seed: 0, firstPlayer: seed.isMultiple(of: 2) ? .host : .guest)
    var moves = 0
    while Rules.outcome(of: state) == nil {
      _ = Rules.advance(&state, by: .zero) { generator.next() }
      // Checking every position of every match takes too long.
      if seed < 500 { try #require(Rules.isPossible(state)) }
      let player = state.result == nil ? state.turn : state.ready.contains(.host) ? .guest : .host
      let move = anyMove(Rules.view(of: state, for: player), &generator)
      try Rules.apply(move, by: player, to: &state)
      moves += 1
      try #require(moves < 5_000)
    }
    #expect(Rules.isPossible(state))
    #expect(state.scores.values.max()! >= 50 && state.scores.values.min()! < 50)
  }
}

@Test("S21-05: leak test: the other hand, the pile and the seed never affect a view")
func leaks() throws {
  let encoder = JSONEncoder()
  encoder.outputFormatting = .sortedKeys
  var positions = 0
  for seed in 0..<300 {
    var generator = SplitMix64(seed: UInt64(seed))
    var state = Rules.initial(seed: 0, firstPlayer: .host)
    _ = Rules.advance(&state, by: .zero) { generator.next() }
    while state.result == nil {
      for player in Player.pair {
        var other = state
        var hidden = state.pile + (state.hands[player.other] ?? [])
        generator.shuffle(&hidden)
        let count = state.hands[player.other]?.count ?? 0
        other.hands[player.other] = Array(hidden[..<count])
        other.pile = Array(hidden[count...])
        #expect(
          try encoder.encode(Rules.view(of: state, for: player))
            == encoder.encode(Rules.view(of: other, for: player)))
        positions += 1
      }
      let move = anyMove(Rules.view(of: state, for: state.turn), &generator)
      try Rules.apply(move, by: state.turn, to: &state)
    }
  }
  #expect(positions >= 1_000)
}

@Test("S21-01: damaged dominoes and saved games are refused")
func damaged() throws {
  var state = Rules.initial(seed: 0, firstPlayer: .host)
  _ = Rules.advance(&state, by: .zero) { 4 }
  let first = try #require(state.hands[.host]?.first)
  try Rules.apply(.play(first, at: .right), by: .host, to: &state)
  let data = try JSONEncoder().encode(state)
  #expect(try JSONDecoder().decode(Rules.State.self, from: data) == state)
  #expect(Rules.isPossible(state))
  for text in ["[]", "[3]", "[4,3]", "[0,7]", "[-1,2]", "[1,2,3]"] {
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode(Tile.self, from: Data(text.utf8))
    }
  }
  func expectImpossible(_ change: (inout Rules.State) -> Void) {
    var wrong = state
    change(&wrong)
    #expect(!Rules.isPossible(wrong))
  }
  expectImpossible { $0.pile.removeLast() }
  expectImpossible { $0.pile[0] = first }
  expectImpossible { $0.round = 0 }
  expectImpossible { $0.scores[.guest] = 60 }
  expectImpossible { $0.scores = [:] }
  expectImpossible { $0.result = .init(hands: $0.hands) }
  for count in [Int.max, 0, -1, 1] {
    expectImpossible { $0.steps.append(.init(player: .guest, action: .drew(count))) }
  }
  expectImpossible { $0.steps.append(.init(player: .guest, action: .passed)) }
  expectImpossible { $0.steps = [] }
  expectImpossible { $0.ready = [.host] }
  expectImpossible {
    $0.pile += $0.hands[.host] ?? []
    $0.hands[.host] = []
  }
}

// MARK: More than two

/// Like `round`, for more players. The host plays next.
private func table(_ hands: [[Tile]], pile: [Tile] = [], played: [Tile]) -> Rules.State {
  var state = Rules.initial(seed: 0, firstPlayer: .host, players: hands.count)
  state.deal(Tile.all)
  state.hands = Dictionary(uniqueKeysWithValues: zip(state.players, hands))
  state.pile = pile
  for tile in played { state.row.add(tile, at: .right) }
  return state
}

@Test("S30-01: three play for themselves and draw")
func three() throws {
  var dealt = Rules.initial(seed: 0, firstPlayer: .third, players: 3)
  #expect(Rules.advance(&dealt, by: .zero) { 5 })
  #expect(dealt.hands.values.allSatisfy { $0.count == 7 } && dealt.pile.count == 7)
  #expect(dealt.turn == .third && dealt.first == .host && Rules.isPossible(dealt))

  var state = table(
    [[t(2, 3), t(0, 1)], [t(6, 6)], [t(3, 5)]], pile: [t(4, 4)], played: [t(1, 2)])
  try Rules.apply(.play(t(2, 3), at: .right), by: .host, to: &state)
  expectRefused(.play(t(3, 5), at: .right), by: .third, in: state)
  expectRefused(.pass, by: .guest, in: state)
  try Rules.apply(.draw, by: .guest, to: &state)
  try Rules.apply(.pass, by: .guest, to: &state)
  #expect(state.turn == .third && state.result == nil)
  try Rules.apply(.play(t(3, 5), at: .right), by: .third, to: &state)
  // 1 of the host, and 12 and 8 of the guest.
  #expect(state.result?.winner == .third && state.result?.points == 21)
  #expect(state.scores == [.host: 0, .guest: 0, .third: 21])
  for player in [Player.guest, .third] {
    try Rules.apply(.nextRound, by: player, to: &state)
    #expect(!Rules.advance(&state, by: .zero) { 1 })
  }

  // Blocked: 5 pips against 7 and 12.
  let hands = [[t(2, 6), t(1, 4)], [t(3, 4)], [t(5, 5), t(1, 1)]]
  var blocked = table(hands, played: [t(0, 2)])
  try Rules.apply(.play(t(2, 6), at: .right), by: .host, to: &blocked)
  #expect(blocked.result?.winner == .host && blocked.result?.points == 2 + 7)
  // The two with the fewest have as many.
  #expect(
    Rules.Result(hands: [.host: [t(1, 4)], .guest: [t(2, 3)], .third: [t(6, 6)]]).winner == nil)
  var tied = table([[t(2, 6), t(1, 4)], [t(2, 3)], [t(5, 5), t(1, 1)]], played: [t(0, 2)])
  let scores = tied.scores
  try Rules.apply(.play(t(2, 6), at: .right), by: .host, to: &tied)
  #expect(tied.result?.winner == nil && tied.result?.points == 0 && tied.scores == scores)

  state.scores = [.host: 60, .guest: 0, .third: 99]
  #expect(Rules.outcome(of: state) == nil)
  state.scores[.third] = 100
  #expect(Rules.outcome(of: state) == .win(.third))
}

@Test("S30-02: four play in pairs, with all dominoes in their hands")
func pairs() throws {
  var dealt = Rules.initial(seed: 0, firstPlayer: .host, players: 4)
  #expect(Rules.advance(&dealt, by: .zero) { 5 })
  #expect(dealt.hands.values.allSatisfy { $0.count == 7 } && dealt.pile.isEmpty)
  #expect(Set(dealt.scores.keys) == [.host, .guest] && Rules.isPossible(dealt))

  // The partner's heavy hand does not matter when somebody goes out.
  var out = table([[t(2, 3)], [t(0, 1)], [t(6, 6), t(5, 6)], [t(1, 1)]], played: [t(1, 2)])
  try Rules.apply(.play(t(2, 3), at: .right), by: .host, to: &out)
  #expect(out.result?.winner == .host && out.result?.points == 3)
  #expect(out.scores == [.host: 3, .guest: 0])

  // Blocked: 4 + 9 against 3 + 8.
  let hands = [[t(2, 6), t(1, 3)], [t(0, 3)], [t(4, 5)], [t(4, 4)]]
  var blocked = table(hands, played: [t(6, 6)])
  try Rules.apply(.play(t(2, 6), at: .right), by: .host, to: &blocked)
  #expect(blocked.result?.winner == .guest && blocked.result?.points == 2)

  out.scores = [.host: 100, .guest: 20]
  #expect(Rules.outcome(of: out) == .winners([.host, .third]))
  out.scores = [.host: 99, .guest: 120]
  #expect(Rules.outcome(of: out) == .winners([.guest, .fourth]))
}

@Test("S30-03: random matches of 3 and 4 finish, and hands and the pile stay hidden")
func randomTables() throws {
  var wins: [Outcome] = []
  for seed in 0..<2_000 {
    var generator = SplitMix64(seed: UInt64(seed))
    let players = Player.table(of: 3 + seed % 2)
    var state = Rules.initial(
      seed: 0, firstPlayer: players[generator.next(below: players.count)], players: players.count)
    var moves = 0
    while Rules.outcome(of: state) == nil {
      _ = Rules.advance(&state, by: .zero) { generator.next() }
      if seed < 400 { try #require(Rules.isPossible(state)) }
      let player =
        state.result == nil ? state.turn : players.first { !state.ready.contains($0) }!
      let view = Rules.view(of: state, for: player)
      if seed.isMultiple(of: 20), state.result == nil {
        // Deal everything again that this player has not seen.
        var changed = state
        var hidden = state.pile + players.filter { $0 != player }.flatMap { state.hands[$0]! }
        generator.shuffle(&hidden)
        for other in players where other != player {
          let count = state.hands[other]!.count
          changed.hands[other] = Array(hidden.prefix(count))
          hidden.removeFirst(count)
        }
        changed.pile = hidden
        #expect(Rules.view(of: changed, for: player) == view)
      }
      try Rules.apply(anyMove(view, &generator), by: player, to: &state)
      moves += 1
      try #require(moves < 5_000)
    }
    #expect(Rules.isPossible(state))
    wins.append(try #require(Rules.outcome(of: state)))
  }
  for outcome: Outcome in [
    .win(.host), .win(.guest), .win(.third), .winners([.host, .third]),
    .winners([.guest, .fourth]),
  ] { #expect(wins.count { $0 == outcome } > 250, "\(outcome)") }

  var state = Rules.initial(seed: 1, firstPlayer: .host, players: 3)
  _ = Rules.advance(&state, by: .zero) { 1 }
  #expect(Rules.isPossible(state))
  let damages: [(inout Rules.State) -> Void] = [
    { $0.turn = .fourth }, { $0.players = Player.pair }, { $0.players = Player.table(of: 4) },
    { $0.scores[.fourth] = 0 }, { $0.scores[.third] = nil }, { $0.hands[.third] = nil },
    { $0.first = .fourth }, { $0.ready = [.fourth] },
  ]
  for damage in damages {
    var copy = state
    damage(&copy)
    #expect(!Rules.isPossible(copy))
  }
}

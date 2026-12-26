import Foundation
import GameCore
import Testing

@testable import PokerRules

private typealias Rules = PokerRules

/// A hand just dealt, with chosen cards. The host has the button.
private func hand(
  host: String = "Ac Ad", guest: String = "Kc Kd", board: String = "2h 3s 7d 9c Jh",
  stacks: (Int, Int) = (1_000, 1_000), number: Int = 1
) -> Rules.State {
  var state = Rules.initial(seed: 0, firstPlayer: .host)
  state.handNumber = number - 1
  state.stacks = [.host: stacks.0, .guest: stacks.1]
  let (h, g) = (cards(host), cards(guest))
  let first = [g[0], h[0], g[1], h[1]] + cards(board)
  let rest = Card.deck.filter { !first.contains($0) }
  state.deal(rest + first.reversed())
  return state
}

private func play(_ moves: [(Player, Rules.Move)], on state: inout Rules.State) throws {
  for (player, move) in moves { try Rules.apply(move, by: player, to: &state) }
}

private func expectRefused(_ move: Rules.Move, by player: Player, in state: Rules.State) {
  var copy = state
  #expect(throws: MoveError.self) { try Rules.apply(move, by: player, to: &copy) }
  #expect(copy == state)
}

private func chips(in state: Rules.State) -> Int {
  state.stacks.values.reduce(0, +) + state.bets.values.reduce(0, +) + state.pot
}

private func encoded(_ value: some Encodable) throws -> Data {
  let encoder = JSONEncoder()
  encoder.outputFormatting = .sortedKeys
  return try encoder.encode(value)
}

private func randomMove(in state: Rules.State, _ generator: inout SplitMix64) -> Rules.Move {
  let view = Rules.view(of: state, for: state.turn!)
  var moves: [Rules.Move] = view.toCall > 0 ? [.fold, .call, .call] : [.check, .check]
  if let limits = view.raiseLimits {
    let range = limits.upperBound - limits.lowerBound + 1
    moves += [
      .raise(to: limits.lowerBound),
      .raise(to: limits.lowerBound + generator.next(below: range)),
    ]
    if generator.next(below: 8) == 0 { moves.append(.raise(to: limits.upperBound)) }
  }
  return moves[generator.next(below: moves.count)]
}

private let checkDown: [(Player, Rules.Move)] =
  [(.host, .call), (.guest, .check)]
  + Array(repeating: [(.guest, .check), (.host, .check)], count: 3).flatMap { $0 }

@Test("S8-03: showdowns, split pots and odd chips are decided correctly")
func showdowns() throws {
  for (host, guest, board, winner) in [
    ("Ac Ad", "Kc Kd", "2h 3s 7d 9c Jh", Player?.some(.host)),
    ("Ac 4d", "Ad 5c", "Ah 9s 8d 7c 2h", nil),  // the kickers on the board play
    ("Ac 4d", "Ad Tc", "Ah 9s 8d 3c 2h", .guest),
    ("6c 9d", "Ac 9h", "2h 3s 4d 5c Kh", .host),  // six-high beats five-high
    ("2c 2d", "3c 3d", "Th Jh Qh Kh Ah", nil),  // the board plays
  ] {
    var state = hand(host: host, guest: guest, board: board)
    try play(checkDown, on: &state)
    let result = try #require(state.result)
    #expect(result.winner == winner && result.pot == 40)
    #expect(result.hands == [.host: cards(host), .guest: cards(guest)])
    let change = winner == nil ? 0 : winner == .host ? 20 : -20
    #expect(state.stacks == [.host: 1_000 + change, .guest: 1_000 - change])
  }
  #expect(Rules.split(41, button: .host) == [.host: 20, .guest: 21])
  #expect(Rules.split(41, button: .guest) == [.host: 21, .guest: 20])
}

@Test("S8-04: blinds, acting order and the button are correct")
func order() throws {
  var state = hand()
  #expect(state.bets == [.host: 10, .guest: 20])
  #expect(state.stacks == [.host: 990, .guest: 980])
  #expect(state.turn == .host)
  expectRefused(.check, by: .host, in: state)
  expectRefused(.call, by: .guest, in: state)
  expectRefused(.nextHand, by: .host, in: state)
  try play([(.host, .call)], on: &state)
  // The big blind may still raise.
  #expect(state.turn == .guest && state.board.isEmpty)
  #expect(Rules.view(of: state, for: .guest).raiseLimits == 40...1_000)
  expectRefused(.fold, by: .guest, in: state)
  expectRefused(.call, by: .guest, in: state)
  try play([(.guest, .check)], on: &state)
  for count in [3, 4, 5] {
    #expect(state.board.count == count && state.turn == .guest && state.pot == 40)
    try play([(.guest, .check)], on: &state)
    #expect(state.turn == .host)
    try play([(.host, .check)], on: &state)
  }
  #expect(state.board == cards("2h 3s 7d 9c Jh"))
  #expect(state.result != nil && state.turn == nil)

  // The next hand waits for both players, and moves the button.
  var seeds = 0
  let seed: () -> UInt64 = {
    seeds += 1
    return 1
  }
  #expect(!Rules.advance(&state, by: .seconds(1), freshSeed: seed))
  try play([(.host, .nextHand)], on: &state)
  expectRefused(.nextHand, by: .host, in: state)
  #expect(!Rules.advance(&state, by: .seconds(1), freshSeed: seed))
  try play([(.guest, .nextHand)], on: &state)
  #expect(Rules.advance(&state, by: .seconds(1), freshSeed: seed))
  #expect(state.button == .guest && state.turn == .guest && state.handNumber == 2)
  #expect(state.bets == [.host: 20, .guest: 10])

  // The first player has the button first.
  for player in Player.allCases {
    var first = Rules.initial(seed: 1, firstPlayer: player)
    #expect(Rules.view(of: first, for: .guest).myCards.isEmpty)
    #expect(Rules.advance(&first, by: .zero, freshSeed: seed))
    #expect(first.button == player && first.turn == player)
  }
  #expect([1, 10, 11, 20, 21].map(Rules.smallBlind) == [10, 10, 20, 20, 40])
}

@Test("S8-05: minimum raises, short all-ins and returned chips are handled correctly")
func betting() throws {
  var state = hand()
  #expect(Rules.view(of: state, for: .host).raiseLimits == 40...1_000)
  for total in [-5, 0, 20, 39, 1_001, .max, .min] {
    expectRefused(.raise(to: total), by: .host, in: state)
  }
  try play([(.host, .raise(to: 100))], on: &state)
  // The raise was 80, so the next is at least 80 more.
  #expect(Rules.view(of: state, for: .guest).raiseLimits == 180...1_000)
  try play([(.guest, .raise(to: 180)), (.host, .call)], on: &state)
  #expect(state.pot == 360 && state.turn == .guest)
  // The minimum starts again at the big blind.
  #expect(Rules.view(of: state, for: .guest).raiseLimits == 20...820)
  try play([(.guest, .raise(to: 50))], on: &state)
  try play([(.host, .fold)], on: &state)
  #expect(state.stacks == [.host: 820, .guest: 1_180])
  #expect(state.result?.winner == .guest && state.result?.pot == 360)

  // An all-in below the minimum raise can be called or folded to, but not raised.
  var short = hand(stacks: (1_000, 130))
  try play([(.host, .raise(to: 100))], on: &short)
  #expect(Rules.view(of: short, for: .guest).raiseLimits == 130...130)
  try play([(.guest, .raise(to: 130))], on: &short)
  #expect(short.minimumRaise == 80)
  #expect(Rules.view(of: short, for: .host).raiseLimits == nil)
  #expect(Rules.view(of: short, for: .host).toCall == 30)
  expectRefused(.raise(to: 1_000), by: .host, in: short)
  try play([(.host, .call)], on: &short)
  #expect(Rules.outcome(of: short) == .win(.host))
  #expect(short.board.count == 5 && short.result?.pot == 260)
  expectRefused(.nextHand, by: .host, in: short)

  // Chips that the other player cannot match come back.
  var returned = hand(host: "Kc Kd", guest: "Ac Ad", stacks: (1_700, 300))
  try play([(.host, .raise(to: 1_700)), (.guest, .call)], on: &returned)
  #expect(returned.stacks == [.host: 1_400, .guest: 600])
  #expect(returned.result?.pot == 600)

  // Blinds larger than a stack: hand 31 has blinds of 80 and 160.
  // The big blind has less than the small blind, so nothing is left to decide.
  var tinyBig = hand(host: "Kc Kd", guest: "Ac Ad", stacks: (1_950, 50), number: 31)
  #expect(tinyBig.result?.pot == 100)
  #expect(tinyBig.stacks == [.host: 1_900, .guest: 100])
  // The big blind is all in for more than the small blind, which may still fold.
  tinyBig = hand(stacks: (1_880, 120), number: 31)
  #expect(tinyBig.turn == .host && tinyBig.result == nil)
  #expect(Rules.view(of: tinyBig, for: .host).toCall == 40)
  #expect(Rules.view(of: tinyBig, for: .host).raiseLimits == nil)
  // The small blind is all in, so the big blind gets the difference back.
  let tinySmall = hand(host: "Ac Ad", guest: "Kc Kd", stacks: (30, 1_970), number: 31)
  #expect(tinySmall.result?.pot == 60)
  #expect(tinySmall.stacks == [.host: 60, .guest: 1_940])
}

@Test("S8-06: 10,000 random matches finish with 2,000 chips after every action")
func randomMatches() throws {
  var wins = [Player.host: 0, .guest: 0]
  var hands = 0
  for seed in 0..<10_000 {
    var generator = SplitMix64(seed: UInt64(seed))
    var state = Rules.initial(
      seed: generator.next(), firstPlayer: seed.isMultiple(of: 2) ? .host : .guest)
    var actions = 0
    while Rules.outcome(of: state) == nil {
      if state.turn != nil {
        try Rules.apply(randomMove(in: state, &generator), by: state.turn!, to: &state)
      } else {
        if state.result != nil {
          for player in Player.allCases { try Rules.apply(.nextHand, by: player, to: &state) }
        }
        #expect(Rules.advance(&state, by: .zero) { generator.next() })
      }
      if chips(in: state) != 2_000 || state.stacks.values.contains(where: { $0 < 0 }) {
        Issue.record("wrong chips in match \(seed): \(state)")
        return
      }
      actions += 1
      try #require(actions < 20_000)
    }
    hands += state.handNumber
    if case .win(let winner) = Rules.outcome(of: state) { wins[winner]! += 1 }
  }
  #expect(wins.values.reduce(0, +) == 10_000)
  #expect(wins.values.allSatisfy { $0 > 4_500 })
  #expect(hands > 50_000)
}

@Test("S8-07: leak test, the guest sees host cards only at a showdown")
func leaks() throws {
  var (folds, showdowns, open) = (0, 0, 0)
  var hands = Set<Int>()
  for seed in 0..<3_000 {
    var generator = SplitMix64(seed: UInt64(seed))
    var state = Rules.initial(seed: generator.next(), firstPlayer: .host)
    #expect(Rules.advance(&state, by: .zero) { generator.next() })
    // Some way into one of the first hands, with either player on the button.
    for _ in 0..<generator.next(below: 4) {
      while state.turn != nil {
        try Rules.apply(randomMove(in: state, &generator), by: state.turn!, to: &state)
      }
      if Rules.outcome(of: state) != nil { break }
      for player in Player.allCases { try Rules.apply(.nextHand, by: player, to: &state) }
      #expect(Rules.advance(&state, by: .zero) { generator.next() })
    }
    for _ in 0..<generator.next(below: 12) where state.turn != nil {
      try Rules.apply(randomMove(in: state, &generator), by: state.turn!, to: &state)
    }
    hands.insert(state.handNumber)
    // Deal every card the guest has not seen again. After a showdown, that is only the deck.
    // Judged by the moves, because a leaked hand would also be in the result.
    let isShown = state.result != nil && state.lastMove != .fold
    var hidden = state.deck + (isShown ? [] : state.cards[.host]!)
    generator.shuffle(&hidden)
    var changed = state
    changed.deck = Array(hidden.prefix(state.deck.count))
    if !isShown { changed.cards[.host] = Array(hidden.suffix(2)) }
    #expect(changed != state)
    let view = Rules.view(of: state, for: .guest)
    #expect(try encoded(view) == encoded(Rules.view(of: changed, for: .guest)))
    if isShown {
      #expect(view.result?.hands?[.host] == state.cards[.host])
      showdowns += 1
    } else if let result = view.result {
      #expect(result.hands == nil && result.values == nil)
      folds += 1
    } else {
      open += 1
    }
  }
  #expect(folds > 300 && showdowns > 300 && open > 300 && hands == [1, 2, 3, 4])
}

@Test("S8-08: each hand takes one fresh seed, which is neither kept nor sent")
func seeds() throws {
  var used: [UInt64] = []
  var generator = SplitMix64(seed: 88)
  let matchSeed: UInt64 = 1_234_567_890_123_456_789
  var state = Rules.initial(seed: matchSeed, firstPlayer: .host)
  var deals = Set<[Card]>()
  for hand in 1...20 {
    let dealt = Rules.advance(&state, by: .zero) {
      used.append(generator.next())
      return used.last!
    }
    #expect(dealt && used.count == hand)
    #expect(!Rules.advance(&state, by: .seconds(5)) { 0 })
    deals.insert(state.cards[.host]! + state.cards[.guest]! + state.deck)
    for text in try [
      encoded(state), encoded(Rules.view(of: state, for: .guest)),
    ].map({ String(decoding: $0, as: UTF8.self) }) {
      #expect(([matchSeed] + used).allSatisfy { !text.contains("\($0)") })
      #expect(!text.localizedCaseInsensitiveContains("seed"))
    }
    try Rules.apply(.fold, by: state.turn!, to: &state)
    for player in Player.allCases { try Rules.apply(.nextHand, by: player, to: &state) }
  }
  #expect(Set(used).count == 20 && deals.count == 20)
}

@Test func damagedSavesAreNotPossible() throws {
  var state = Rules.initial(seed: 1, firstPlayer: .host)
  #expect(Rules.isPossible(state))
  #expect(Rules.advance(&state, by: .zero) { 1 })
  #expect(Rules.isPossible(state))
  let damages: [(inout Rules.State) -> Void] = [
    { $0.stacks[.host] = .max }, { $0.stacks[.host]! += 1 }, { $0.handNumber = .max },
    { $0.minimumRaise = .max }, { $0.deck = [] }, { $0.cards[.guest] = [] },
    { $0.deck[0] = $0.deck[1] }, { $0.bets[.guest] = -20 },
  ]
  for damage in damages {
    var copy = state
    damage(&copy)
    #expect(!Rules.isPossible(copy))
  }
}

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
  #expect(Rules.split(41, among: [.guest, .host]) == [.host: 20, .guest: 21])
  #expect(Rules.split(41, among: [.host, .guest]) == [.host: 21, .guest: 20])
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
  for player in Player.pair {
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
          for player in Player.pair { try Rules.apply(.nextHand, by: player, to: &state) }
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

@Test("S8-07: leak test, the guest sees host cards only once the hand is over")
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
      for player in Player.pair { try Rules.apply(.nextHand, by: player, to: &state) }
      #expect(Rules.advance(&state, by: .zero) { generator.next() })
    }
    for _ in 0..<generator.next(below: 12) where state.turn != nil {
      try Rules.apply(randomMove(in: state, &generator), by: state.turn!, to: &state)
    }
    hands.insert(state.handNumber)
    // Deal every card the guest has not seen again. After the hand, that is only the deck.
    let isShown = state.result != nil
    var hidden = state.deck + (isShown ? [] : state.cards[.host]!)
    generator.shuffle(&hidden)
    var changed = state
    changed.deck = Array(hidden.prefix(state.deck.count))
    if !isShown { changed.cards[.host] = Array(hidden.suffix(2)) }
    #expect(changed != state)
    let view = Rules.view(of: state, for: .guest)
    #expect(try encoded(view) == encoded(Rules.view(of: changed, for: .guest)))
    if isShown {
      #expect(view.result?.hands == state.cards)
      let isFold = state.lastMove == .fold
      #expect((view.result?.values == nil) == isFold)
      if isFold { folds += 1 } else { showdowns += 1 }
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
    for player in Player.pair { try Rules.apply(.nextHand, by: player, to: &state) }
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

// MARK: More than two

/// A hand just dealt at a larger table, with chosen cards. The host has the button, and the chips
/// need not add up. Nobody without chips gets cards.
private func table(
  _ hands: [String], board: String = "2h 3s 7d 9c Jh", stacks: [Int], number: Int = 1
) -> Rules.State {
  var state = Rules.initial(seed: 0, firstPlayer: .host, players: hands.count)
  state.handNumber = number - 1
  for (player, stack) in zip(state.players, stacks) { state.stacks[player] = stack }
  let order = (state.players.following(.host) + [.host]).filter { state.stacks[$0]! > 0 }
  let dealt = order.map { cards(hands[state.players.firstIndex(of: $0)!]) }
  let first = dealt.map { $0[0] } + dealt.map { $0[1] } + cards(board)
  state.deal(Card.deck.filter { !first.contains($0) } + first.reversed())
  return state
}

@Test("S31-01: with three, blinds, the button and turns go round the table")
func tableOrder() throws {
  let hands = ["Ac Ad", "Kc Kd", "Qc Qd"]
  var state = table(hands, stacks: [1_000, 1_000, 1_000])
  #expect(state.bets == [.host: 0, .guest: 10, .third: 20] && state.turn == .host)
  expectRefused(.check, by: .host, in: state)
  expectRefused(.call, by: .guest, in: state)
  try play([(.host, .call), (.guest, .call)], on: &state)
  // The big blind may still raise.
  #expect(state.turn == .third && state.board.isEmpty)
  #expect(Rules.view(of: state, for: .third).raiseLimits == 40...1_000)
  try play([(.third, .raise(to: 60)), (.host, .call), (.guest, .fold)], on: &state)
  #expect(state.board.count == 3 && state.pot == 140 && state.turn == .third)
  #expect(Rules.view(of: state, for: .host).folded == [.guest])
  // Whoever has folded is skipped.
  try play([(.third, .raise(to: 100)), (.host, .fold)], on: &state)
  #expect(state.result?.winnings == [.third: 140] && state.result?.values == nil)
  #expect(state.result?.hands.count == 3)
  #expect(state.stacks == [.host: 940, .guest: 980, .third: 1_080])
  for player in state.players {
    #expect(!Rules.advance(&state, by: .zero) { 1 })
    try Rules.apply(.nextHand, by: player, to: &state)
  }
  #expect(Rules.advance(&state, by: .zero) { 1 })
  #expect(state.button == .guest && state.turn == .guest)
  #expect(state.bets == [.host: 20, .guest: 0, .third: 10])

  // With four, the one after the big blind starts.
  let four = table(hands + ["Jc Jd"], stacks: [1_000, 1_000, 1_000, 1_000])
  #expect(four.turn == .fourth && four.bets[.guest] == 10 && four.bets[.third] == 20)
}

@Test("S31-02: whoever is all in for less wins only as much from each of the others")
func sidePots() throws {
  // The host has the best hand and the fewest chips.
  var state = table(
    ["Ac Ad", "Kc Kd", "Qc Qd", "5c 4d"], stacks: [100, 300, 1_000, 1_000])
  try play(
    [
      (.fourth, .call), (.host, .raise(to: 100)), (.guest, .raise(to: 300)),
      (.third, .raise(to: 1_000)), (.fourth, .fold),
    ], on: &state)
  // 20 of the fourth are in the first pot.
  #expect(state.result?.winnings == [.host: 320, .guest: 400])
  #expect(state.stacks == [.host: 320, .guest: 400, .third: 700, .fourth: 980])
  #expect(state.result?.pot == 720 && state.result?.winner == nil)
  #expect(state.result?.values?.count == 3)

  // Splitting one of the pots: the odd chips go to whoever comes first after the button.
  let (high, low) = (
    HandValue(best: cards("Ac Ad 2h 3s 7d")), HandValue(best: cards("Kc Kd 2h 3s 7d"))
  )
  let order: [Player] = [.guest, .third, .fourth, .host]
  #expect(
    Rules.winnings(
      from: [.host: 7, .guest: 7, .third: 20, .fourth: 20],
      values: [.host: high, .guest: high, .third: low, .fourth: low], order: order)
      == [.guest: 14, .host: 14, .third: 13, .fourth: 13])
  #expect(
    Rules.winnings(
      from: [.host: 5, .guest: 5, .third: 5], values: [.host: high, .guest: high, .third: low],
      order: order) == [.guest: 8, .host: 7])
}

@Test("S31-02: a short all-in does not let those who have acted raise again")
func shortAllIn() throws {
  var state = table(["Ac Ad", "Kc Kd", "Qc Qd"], stacks: [1_000, 130, 1_000])
  try play([(.host, .raise(to: 100)), (.guest, .raise(to: 130))], on: &state)
  // The third has not acted, so they may: 80 more than 130.
  #expect(Rules.view(of: state, for: .third).raiseLimits == 210...1_000)
  var raised = state
  try play([(.third, .call)], on: &state)
  #expect(state.turn == .host && Rules.view(of: state, for: .host).toCall == 30)
  #expect(Rules.view(of: state, for: .host).raiseLimits == nil)
  expectRefused(.raise(to: 500), by: .host, in: state)
  try play([(.host, .call)], on: &state)
  #expect(state.board.count == 3 && state.pot == 390 && state.turn == .third)
  // A full raise does.
  try play([(.third, .raise(to: 210))], on: &raised)
  #expect(Rules.view(of: raised, for: .host).raiseLimits == 290...1_000)
}

@Test("S31-03: whoever has no chips left is out, and the last one with chips wins")
func elimination() throws {
  var state = table(["Ac Ad", "Kc Kd", "Qc Qd"], stacks: [1_000, 1_000, 1_000])
  try play(
    [(.host, .raise(to: 1_000)), (.guest, .call), (.third, .fold)], on: &state)
  #expect(state.stacks == [.host: 2_020, .guest: 0, .third: 980])
  #expect(Rules.outcome(of: state) == nil && Rules.isPossible(state))
  expectRefused(.nextHand, by: .guest, in: state)
  try play([(.host, .nextHand), (.third, .nextHand)], on: &state)
  #expect(Rules.advance(&state, by: .zero) { 1 })
  // The button skips the guest. With two left, it has the small blind and starts.
  #expect(state.button == .third && state.turn == .third)
  #expect(state.bets == [.host: 20, .guest: 0, .third: 10] && state.cards[.guest] == nil)
  let view = Rules.view(of: state, for: .guest)
  #expect(view.dealt == [.host, .third] && view.myCards.isEmpty && view.raiseLimits == nil)
  #expect(Rules.isPossible(state))

  // Two go out at once.
  var last = table(["Ac Ad", "Kc Kd", "Qc Qd"], stacks: [2_000, 500, 500])
  try play(
    [(.host, .raise(to: 2_000)), (.guest, .call), (.third, .call)], on: &last)
  #expect(Rules.outcome(of: last) == .win(.host) && last.stacks[.host] == 3_000)
}

/// What a player gets if each chip is won on its own, which takes long but is hard to get wrong.
private func chipByChip(
  _ paid: [Player: Int], _ values: [Player: HandValue]
) -> [Player: Double] {
  var winnings: [Player: Double] = [:]
  for chip in 1...(paid.values.max() ?? 1) {
    let count = paid.values.count { $0 >= chip }
    let contenders = values.filter { paid[$0.key]! >= chip }
    let best = contenders.values.max()
    let winners = contenders.filter { $0.value == best }.keys
    for player in winners {
      winnings[player, default: 0] += Double(count) / Double(winners.count)
    }
  }
  return winnings
}

@Test("S31-04: random matches of 3 and 4 finish, with all chips, and hands stay hidden")
func randomTables() throws {
  var (wins, several): ([Player: Int], Int) = ([:], 0)
  for seed in 0..<2_000 {
    var generator = SplitMix64(seed: UInt64(seed))
    let players = Player.table(of: 3 + seed % 2)
    var state = Rules.initial(
      seed: 0, firstPlayer: players[generator.next(below: players.count)], players: players.count)
    var actions = 0
    while Rules.outcome(of: state) == nil {
      if let turn = state.turn {
        let before = state
        try Rules.apply(randomMove(in: state, &generator), by: turn, to: &state)
        if let result = state.result, let values = result.values, actions < 200 {
          // What everyone lost in this hand is what they had put in.
          var paid: [Player: Int] = [:]
          for player in players where before.cards[player] != nil {
            paid[player] =
              before.stacks[player]! + before.bets[player]! + before.paid[player, default: 0]
              - state.stacks[player]! + result.winnings[player, default: 0]
          }
          let expected = chipByChip(paid, values)
          for player in players {
            let difference =
              expected[player, default: 0] - Double(result.winnings[player, default: 0])
            #expect(abs(difference) < 4)
          }
          if result.winnings.count > 1 { several += 1 }
        }
        let me = players[seed % players.count]
        if state.result == nil, actions == seed % 30 {
          // Deal every card again that this player has not seen.
          var changed = state
          let others = players.filter { $0 != me && state.cards[$0] != nil }
          var hidden = state.deck + others.flatMap { state.cards[$0]! }
          generator.shuffle(&hidden)
          for other in others {
            changed.cards[other] = Array(hidden.suffix(2))
            hidden.removeLast(2)
          }
          changed.deck = hidden
          #expect(changed != state)
          #expect(Rules.view(of: changed, for: me) == Rules.view(of: state, for: me))
        }
      } else {
        for player in players where state.result != nil && !state.ready.contains(player) {
          try Rules.apply(.nextHand, by: player, to: &state)
        }
        #expect(Rules.advance(&state, by: .zero) { generator.next() })
      }
      try #require(Rules.isPossible(state) && chips(in: state) == players.count * 1_000)
      actions += 1
      try #require(actions < 20_000)
    }
    if case .win(let winner) = Rules.outcome(of: state) { wins[winner, default: 0] += 1 }
  }
  #expect(wins.values.reduce(0, +) == 2_000)
  #expect(wins.count == 4 && wins.values.allSatisfy { $0 > 150 })
  #expect(several > 100)

  var state = Rules.initial(seed: 1, firstPlayer: .host, players: 3)
  _ = Rules.advance(&state, by: .zero) { 1 }
  let damages: [(inout Rules.State) -> Void] = [
    { $0.turn = .fourth }, { $0.button = .fourth }, { $0.folded = [.fourth] },
    { $0.cards[.third] = nil }, { $0.stacks[.third] = nil }, { $0.paid = [.host: 20] },
    { $0.stacks[.fourth] = 0 }, { $0.ready = [.fourth] },
  ]
  for damage in damages {
    var copy = state
    damage(&copy)
    #expect(!Rules.isPossible(copy))
  }
}

@Test("S31-02: a big blind with too few chips does not make it cheaper for the others")
func shortBigBlind() throws {
  var state = table(["Ac Ad", "Kc Kd", "Qc Qd"], stacks: [1_000, 1_000, 5])
  #expect(state.bets == [.host: 0, .guest: 10, .third: 5] && state.turn == .host)
  #expect(Rules.view(of: state, for: .host).toCall == 20)
  #expect(Rules.view(of: state, for: .host).raiseLimits == 40...1_000)
  try play([(.host, .call)], on: &state)
  expectRefused(.check, by: .guest, in: state)
  try play([(.guest, .call)], on: &state)
  #expect(state.board.count == 3 && state.pot == 45 && state.turn == .guest)

  // Once only one of them can still bet, there is no side pot to play for.
  let lone = table(["Ac Ad", "Kc Kd", "Qc Qd"], stacks: [1_000, 10, 5])
  #expect(Rules.view(of: lone, for: .host).toCall == 10)
  #expect(Rules.view(of: lone, for: .host).raiseLimits == nil)
}

@Test("S31-04: saves in which nobody can go on are refused")
func stuckSaves() throws {
  let state = table(["Ac Ad", "Kc Kd", "Qc Qd"], stacks: [1_000, 1_000, 1_000])
  #expect(Rules.isPossible(state))
  for damage: (inout Rules.State) -> Void in [
    { $0.turn = nil }, { $0.ready = Set($0.players) }, { $0.folded = Set($0.players) },
    { $0.folded = [.host] },
  ] {
    var copy = state
    damage(&copy)
    #expect(!Rules.isPossible(copy))
  }
}

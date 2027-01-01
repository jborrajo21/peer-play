import Foundation
import GameCore
import Testing

@testable import LiarsDiceRules

private typealias Rules = LiarsDiceRules
private typealias Bid = LiarsDiceRules.Bid

private func state(
  host: [Int], guest: [Int], turn: Player = .host, bid: Bid? = nil
) -> Rules.State {
  var state = Rules.initial(seed: 1, firstPlayer: turn)
  state.dice = [.host: host, .guest: guest]
  state.bid = bid
  state.bidder = bid == nil ? nil : turn.other
  return state
}

private func encoded(_ view: Rules.PlayerView) throws -> Data {
  let encoder = JSONEncoder()
  encoder.outputFormatting = .sortedKeys
  return try encoder.encode(view)
}

private func expectRefused(_ move: Rules.Move, by player: Player, in state: Rules.State) {
  var copy = state
  #expect(throws: MoveError.self) { try Rules.apply(move, by: player, to: &copy) }
  #expect(copy == state)
}

@Test("S6-01: every bid is accepted or refused correctly against every other, with 10 dice")
func bids() throws {
  let all = (1...10).flatMap { count in (1...6).map { Bid(count: count, face: $0) } }
  var accepted = 0
  for (rank, current) in all.enumerated() {
    let state = state(host: [1, 1, 1, 1, 1], guest: [1, 1, 1, 1, 1], bid: current)
    for (otherRank, bid) in all.enumerated() {
      // Listed by count and then face, so a bid is higher exactly when it comes later.
      if otherRank > rank {
        var copy = state
        try Rules.apply(.bid(bid), by: .host, to: &copy)
        #expect(copy.bid == bid && copy.turn == .guest)
        accepted += 1
      } else {
        expectRefused(.bid(bid), by: .host, in: state)
      }
    }
  }
  #expect(accepted == 60 * 59 / 2)
}

@Test("S6-02: the right player loses a die when a bid is met, exceeded or missed")
func calls() throws {
  // There are four threes in all. The guest bid, and the host calls.
  for (count, loser) in [(4, Player.host), (3, .host), (1, .host), (5, .guest), (10, .guest)] {
    var state = state(
      host: [1, 3, 3, 5, 6], guest: [2, 2, 3, 3, 4], bid: Bid(count: count, face: 3))
    try Rules.apply(.callLiar, by: .host, to: &state)
    let reveal = try #require(state.reveal)
    #expect(reveal.actualCount == 4)
    #expect(reveal.loser == loser)
    #expect(reveal.bidder == .guest)

    try Rules.apply(.nextRound, by: .host, to: &state)
    expectRefused(.nextRound, by: .host, in: state)
    #expect(state.reveal != nil)  // waits for both
    try Rules.apply(.nextRound, by: .guest, to: &state)
    #expect(state.dice[loser]?.count == 4 && state.dice[loser.other]?.count == 5)
    #expect(state.turn == loser)
    #expect(state.bid == nil && state.reveal == nil && state.round == 2)
  }

  // Ones are not wild.
  var ones = state(host: [1, 1, 1, 1, 1], guest: [1, 1, 1, 1, 6], bid: Bid(count: 2, face: 6))
  try Rules.apply(.callLiar, by: .host, to: &ones)
  #expect(ones.reveal?.actualCount == 1)
}

@Test("S6-03: early calls, turns out of order and impossible bids are refused")
func refusals() throws {
  let fresh = state(host: [1, 2, 3, 4, 5], guest: [1, 2, 3, 4, 5])
  expectRefused(.callLiar, by: .host, in: fresh)
  expectRefused(.bid(Bid(count: 1, face: 1)), by: .guest, in: fresh)
  expectRefused(.nextRound, by: .host, in: fresh)
  for bid in [(1, 0), (1, 7), (1, -1), (0, 3), (-1, 3), (11, 3), (.max, .max)] {
    expectRefused(.bid(Bid(count: bid.0, face: bid.1)), by: .host, in: fresh)
  }
  var called = fresh
  try Rules.apply(.bid(Bid(count: 1, face: 1)), by: .host, to: &called)
  expectRefused(.callLiar, by: .host, in: called)
  try Rules.apply(.callLiar, by: .guest, to: &called)
  expectRefused(.bid(Bid(count: 5, face: 5)), by: .guest, in: called)
  expectRefused(.callLiar, by: .guest, in: called)
}

@Test("S6-04: losing the last die loses, and 10,000 random matches finish")
func elimination() throws {
  var last = state(host: [2], guest: [3, 3], bid: Bid(count: 2, face: 3))
  try Rules.apply(.callLiar, by: .host, to: &last)
  #expect(Rules.outcome(of: last) == .win(.guest))
  expectRefused(.nextRound, by: .host, in: last)

  var wins = [Player.host: 0, .guest: 0]
  for seed in 0..<10_000 {
    var generator = SplitMix64(seed: UInt64(seed))
    var state = Rules.initial(
      seed: generator.next(), firstPlayer: seed.isMultiple(of: 2) ? .host : .guest)
    var total = 10
    while Rules.outcome(of: state) == nil {
      if state.reveal != nil {
        for player in Player.pair { try Rules.apply(.nextRound, by: player, to: &state) }
        #expect(state.totalDice == total - 1)
        total = state.totalDice
      } else if let bid = state.bid, bid.count == total || generator.next(below: 3) == 0 {
        try Rules.apply(.callLiar, by: state.turn, to: &state)
      } else {
        let next = Bid(
          count: (state.bid?.count ?? 0) + 1, face: generator.next(below: 6) + 1)
        try Rules.apply(.bid(next), by: state.turn, to: &state)
      }
    }
    #expect(state.round <= 9)
    if case .win(let winner) = Rules.outcome(of: state) { wins[winner]! += 1 }
  }
  #expect(wins.values.reduce(0, +) == 10_000)
  #expect(wins.values.allSatisfy { $0 > 3_000 })
}

@Test("S6-05: leak test, host dice reach the guest only in the reveal")
func leaks() throws {
  var compared = 0
  for seed in 0..<1_000 {
    var generator = SplitMix64(seed: UInt64(seed))
    var state = Rules.initial(seed: generator.next(), firstPlayer: .host)
    for _ in 0..<generator.next(below: 25) where Rules.outcome(of: state) == nil {
      if state.reveal != nil {
        for player in Player.pair { try Rules.apply(.nextRound, by: player, to: &state) }
      } else if let bid = state.bid, bid.count == state.totalDice || generator.next(below: 4) == 0 {
        try Rules.apply(.callLiar, by: state.turn, to: &state)
      } else {
        let next = Bid(count: (state.bid?.count ?? 0) + 1, face: generator.next(below: 6) + 1)
        try Rules.apply(.bid(next), by: state.turn, to: &state)
      }
    }
    var changed = state
    changed.generator = SplitMix64(seed: generator.next())
    if state.reveal == nil {
      changed.dice[.host] = state.dice[.host]?.map { $0 % 6 + 1 }
      compared += 1
    }
    #expect(changed != state)
    let view = Rules.view(of: state, for: .guest)
    #expect(try encoded(view) == encoded(Rules.view(of: changed, for: .guest)))
    if let reveal = view.reveal { #expect(reveal.hands[.host] == state.dice[.host]) }
  }
  #expect(compared >= 700)

  // A seeded game rolls the same dice on every launch.
  #expect(
    Rules.initial(seed: 42, firstPlayer: .host).dice == [
      .host: [1, 1, 2, 2, 5], .guest: [1, 2, 2, 3, 3],
    ])
}

@Test func damagedStatesAreRefusedWhenDecoded() throws {
  var state = Rules.initial(seed: 1, firstPlayer: .host)
  try Rules.apply(.bid(Bid(count: 1, face: 1)), by: .host, to: &state)
  try Rules.apply(.callLiar, by: .guest, to: &state)
  let view = Rules.view(of: state, for: .guest)
  #expect(try JSONDecoder().decode(Rules.State.self, from: JSONEncoder().encode(state)) == state)
  #expect(try JSONDecoder().decode(Rules.PlayerView.self, from: encoded(view)) == view)

  func damaged(_ value: some Encodable, _ key: String, _ replacement: Any) throws -> Data {
    let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(value))
    var fields = try #require(object as? [String: Any])
    #expect(fields[key] != nil)
    fields[key] = replacement
    return try JSONSerialization.data(withJSONObject: fields)
  }
  for count in [-1, 6, Int.max] {
    let data = try damaged(view, "diceCounts", ["host", count, "guest", 5])
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode(Rules.PlayerView.self, from: data)
    }
  }
  for dice in [[0], [7], [1, 1, 1, 1, 1, 1]] {
    let data = try damaged(view, "myDice", dice)
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode(Rules.PlayerView.self, from: data)
    }
  }
  for (key, value) in [("count", 0), ("count", 21), ("count", .max), ("face", 0), ("face", 7)] {
    let data = try damaged(Bid(count: 1, face: 1), key, value)
    #expect(throws: DecodingError.self) { try JSONDecoder().decode(Bid.self, from: data) }
  }

  // A save in which the loser has no dice is over instead of dealing a negative number.
  var empty = LiarsDiceRulesTests.state(host: [], guest: [3, 3], bid: Bid(count: 2, face: 3))
  try Rules.apply(.callLiar, by: .host, to: &empty)
  #expect(Rules.outcome(of: empty) == .win(.guest))
}

// MARK: More than two

@Test("S26-01: bids go round the table, and the last bidder or the caller loses a die")
func roundTheTable() throws {
  var state = Rules.initial(seed: 3, firstPlayer: .third, players: 4)
  #expect(state.totalDice == 20)
  state.dice = [.host: [2, 2], .guest: [], .third: [3], .fourth: [3, 4, 5]]
  try Rules.apply(.bid(Bid(count: 1, face: 3)), by: .third, to: &state)
  try Rules.apply(.bid(Bid(count: 2, face: 3)), by: .fourth, to: &state)
  try Rules.apply(.bid(Bid(count: 3, face: 3)), by: .host, to: &state)
  // The guest is out.
  #expect(state.turn == .third)
  expectRefused(.bid(Bid(count: 4, face: 3)), by: .guest, in: state)

  var missed = state
  try Rules.apply(.callLiar, by: .third, to: &missed)
  #expect(missed.reveal?.bidder == .host && missed.reveal?.loser == .host)
  expectRefused(.nextRound, by: .guest, in: missed)
  for player in [Player.host, .third, .fourth] {
    #expect(missed.reveal != nil)
    try Rules.apply(.nextRound, by: player, to: &missed)
  }
  #expect(missed.turn == .host && missed.dice[.host]?.count == 1)

  // Whoever loses the last die is out, and the next player begins.
  state.bid = Bid(count: 2, face: 3)
  try Rules.apply(.callLiar, by: .third, to: &state)
  #expect(state.reveal?.loser == .third && Rules.outcome(of: state) == nil)
  expectRefused(.nextRound, by: .third, in: state)
  for player in [Player.host, .fourth] { try Rules.apply(.nextRound, by: player, to: &state) }
  #expect(state.turn == .fourth && state.dice[.third]?.isEmpty == true)
}

@Test("S26-02: random matches of 3 and 4 end with one winner, and no view tells other dice")
func randomTables() throws {
  var generator = SplitMix64(seed: 26)
  for game in 0..<2_000 {
    let count = 3 + game % 2
    let players = Player.table(of: count)
    var state = Rules.initial(
      seed: generator.next(), firstPlayer: generator.pick(players) ?? .host, players: count)
    var steps = 0
    while Rules.outcome(of: state) == nil, steps < 5_000 {
      steps += 1
      if let reveal = state.reveal {
        let counts = state.countsAfter(reveal)
        for player in players where (counts[player] ?? 0) > 0 {
          try Rules.apply(.nextRound, by: player, to: &state)
        }
        continue
      }
      let player = state.turn
      #expect(state.dice[player]?.isEmpty == false)
      let view = Rules.view(of: state, for: player)
      var changed = state
      for other in players where other != player {
        changed.dice[other] = changed.dice[other]?.map { 7 - $0 }
      }
      #expect(Rules.view(of: changed, for: player) == view)
      let bids = (1...view.totalDice).flatMap { count in (1...6).map { Bid(count: count, face: $0) }
      }
      .filter { Rules.isLegal($0, after: view.bid, totalDice: view.totalDice) }
      let isCall = view.bid != nil && (bids.isEmpty || generator.chance(0.4))
      try Rules.apply(
        isCall ? .callLiar : .bid(bids[generator.next(below: min(6, bids.count))]),
        by: player, to: &state)
    }
    guard case .win(let winner) = Rules.outcome(of: state) else {
      Issue.record("game \(game) did not end")
      return
    }
    let counts = state.countsAfter(try #require(state.reveal))
    #expect(counts.allSatisfy { ($0.value > 0) == ($0.key == winner) })
    #expect(try JSONDecoder().decode(Rules.State.self, from: JSONEncoder().encode(state)) == state)
  }
  // A hand for a seat that nobody has.
  var state = Rules.initial(seed: 1, firstPlayer: .host)
  state.dice[.fourth] = [1]
  let data = try JSONEncoder().encode(state)
  #expect(throws: DecodingError.self) { try JSONDecoder().decode(Rules.State.self, from: data) }
  let good = Rules.initial(seed: 1, firstPlayer: .host, players: 3)
  for damage: (inout Rules.State) -> Void in [
    { $0.turn = .fourth }, { ($0.bid, $0.bidder) = (Bid(count: 1, face: 1), .fourth) },
    { $0.ready = [.fourth] }, { $0.dice[.host] = [] },
  ] {
    var copy = good
    damage(&copy)
    let data = try JSONEncoder().encode(copy)
    #expect(throws: DecodingError.self) { try JSONDecoder().decode(Rules.State.self, from: data) }
  }
}

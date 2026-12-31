import GameCore
import Testing

@testable import DotsAndBoxesRules

/// Plays whole games between two levels. Returns how many points the first one made, with half
/// a point for a draw. Every move has to be allowed.
private func points(
  _ first: Difficulty, _ second: Difficulty, games: Int, seed: UInt64 = 1
) async -> Double {
  await withTaskGroup(of: Double.self) { group in
    for game in 0..<games {
      group.addTask { play(first, second, seed: seed &* 1_000 &+ UInt64(game)) }
    }
    return await group.reduce(0, +)
  }
}

private func play(_ first: Difficulty, _ second: Difficulty, seed: UInt64) -> Double {
  var generator = SplitMix64(seed: seed)
  let starts: Player = seed.isMultiple(of: 2) ? .host : .guest
  var state = DotsAndBoxesRules.initial(seed: generator.next(), firstPlayer: starts)
  for _ in 0..<20000 {
    if let outcome = DotsAndBoxesRules.outcome(of: state) {
      return outcome == .win(.host) ? 1 : outcome == .draw ? 0.5 : 0
    }
    var hasMoved = DotsAndBoxesRules.advance(&state, by: .zero) { generator.next() }
    for (player, level) in [(Player.host, first), (.guest, second)]
    where DotsAndBoxesRules.outcome(of: state) == nil {
      let view = DotsAndBoxesRules.view(of: state, for: player)
      guard
        let move = DotsAndBoxesRules.computerMove(
          in: view, for: player, difficulty: level, using: &generator)
      else { continue }
      do { try DotsAndBoxesRules.apply(move, by: player, to: &state) } catch {
        Issue.record("\(level) played \(move), which is not allowed: \(error)")
        return 0
      }
      // Medium and hard give nothing away while there is another way.
      let position = DotsPosition(drawn: view.lines.map(\.index))
      if level != .easy, position.taking == nil, position.free.contains(where: position.isSafe) {
        #expect(position.isSafe(move.line.index), "\(level) gave a box away")
      }
      hasMoved = true
    }
    guard hasMoved else {
      Issue.record("Nobody moved")
      return 0
    }
  }
  Issue.record("The game did not end")
  return 0
}

@Test("S20-04: the computer only makes allowed moves, and harder levels win more")
func levels() async {
  let games = 100
  let medium = await points(.medium, .easy, games: games)
  let hard = await points(.hard, .medium, games: games)
  #expect(medium / Double(games) > 0.9, "medium against easy: \(medium)")
  #expect(hard / Double(games) > 0.8, "hard against medium: \(hard)")
}

/// Everything drawn but these.
private func position(free: [DotsAndBoxesRules.Line]) -> DotsPosition {
  DotsPosition(drawn: DotsAndBoxesRules.Line.all.filter { !free.contains($0) }.map(\.index))
}

@Test("S20-04: hard leaves the last two boxes of a row, if that wins the next row")
func refusing() {
  // Two rows of five boxes, each open at both ends. The first one has been opened at its left.
  let first = (1...5).map { DotsAndBoxesRules.Line.vertical(row: 0, column: $0) }
  let second = (0...5).map { DotsAndBoxesRules.Line.vertical(row: 2, column: $0) }
  var free = first + second
  var state = position(free: free)
  #expect(state.gift == 5)
  var generator = SplitMix64(seed: 3)
  // Takes three, and then the line at the far end instead of the last two boxes.
  for expected in [first[0], first[1], first[2], first[4]] {
    #expect(state.taking != nil)
    var lines = state.free
    generator.shuffle(&lines)
    var search = DotsSearch(limit: DotsAndBoxesRules.computerLimit)
    #expect(search.best(in: state, free: lines) == expected.index)
    #expect(state.careful(lines) != first[4].index)
    free.removeAll { $0 == expected }
    state = position(free: free)
  }
}

@Test("S20-04: single boxes are taken before those in a row")
func order() {
  // Three boxes in a row at the top left, open only to each other, and a single one further down.
  let row = [DotsAndBoxesRules.Line.vertical(row: 0, column: 1), .vertical(row: 0, column: 2)]
  let single = DotsAndBoxesRules.Line.vertical(row: 4, column: 0)
  #expect(position(free: row + [single]).taking == single.index)
  #expect(position(free: row).taking == row[0].index)
}

@Test("S20-04: medium and hard give nothing away while there is another way")
func safety() {
  // Box 12 has two sides, so a third one would give it away. All others have none.
  let sides = DotsAndBoxesRules.sides[12]
  let state = DotsPosition(drawn: [sides[0].index, sides[2].index])
  #expect(!state.isSafe(sides[1].index) && !state.isSafe(sides[3].index))
  for seed in 0..<20 {
    var generator = SplitMix64(seed: UInt64(seed))
    var lines = state.free
    generator.shuffle(&lines)
    var search = DotsSearch(limit: 2_000)
    for line in [state.careful(lines), search.best(in: state, free: lines)] {
      #expect(line.map(state.isSafe) == true)
    }
    #expect(search.count <= 2_001)
  }
}

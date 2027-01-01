import GameCore

extension DotsAndBoxesRules: ComputerPlayable {
  /// How many positions the computer looks at before a move, at most.
  static let computerLimit = 60_000

  public static func computerMove(
    in view: PlayerView, for player: Player, difficulty: Difficulty,
    using generator: inout SplitMix64
  ) -> Move? {
    guard view.turn == player, view.grid.size == Grid.small.size,
      view.lines.count < Grid.small.lineCount
    else { return nil }
    let position = DotsPosition(drawn: view.lines.map(\.index))
    // Chance decides between equal moves, so that games differ.
    var free = position.free
    generator.shuffle(&free)
    let line: Int?
    switch difficulty {
    case .easy:
      // Often misses a box, and does not see what it gives away.
      line = generator.chance(0.5) ? free.first : free.first(where: position.takesBox) ?? free.first
    case .medium: line = position.careful(free)
    case .hard:
      var search = DotsSearch(limit: computerLimit)
      line = search.best(in: position, free: free)
    }
    return line.map { Move(line: Grid.small.lines[$0]) }
  }
}

/// The lines that are drawn on the grid for two, and how many sides each box has.
struct DotsPosition {
  private(set) var drawn: UInt64 = 0
  private(set) var sides = [Int8](repeating: 0, count: DotsAndBoxesRules.Grid.small.boxCount)
  private(set) var freeCount = DotsAndBoxesRules.Grid.small.lineCount

  private static let boxes = DotsAndBoxesRules.Grid.small.lines.map {
    DotsAndBoxesRules.Grid.small.boxes(of: $0)
  }
  private static let lines = DotsAndBoxesRules.Grid.small.sides.map { $0.map(\.index) }

  init(drawn lines: [Int]) {
    for line in lines { _ = draw(line) }
  }

  func isFree(_ line: Int) -> Bool { drawn & (1 << UInt64(line)) == 0 }

  var free: [Int] { (0..<DotsAndBoxesRules.Grid.small.lineCount).filter(isFree) }

  /// Returns how many boxes it finishes.
  mutating func draw(_ line: Int) -> Int {
    drawn |= 1 << UInt64(line)
    freeCount -= 1
    var finished = 0
    for box in Self.boxes[line] {
      sides[box] += 1
      if sides[box] == 4 { finished += 1 }
    }
    return finished
  }

  func takesBox(_ line: Int) -> Bool { Self.boxes[line].contains { sides[$0] == 3 } }

  /// Whether it leaves nothing to take. Only for lines that take nothing themselves.
  func isSafe(_ line: Int) -> Bool { Self.boxes[line].allSatisfy { sides[$0] < 2 } }

  /// How many boxes can be taken one after the other from here.
  var gift: Int {
    var copy = self
    var total = 0
    while let line = copy.taking { total += copy.draw(line) }
    return total
  }

  /// A line that finishes a box, if there is one. If possible one that leads to no other box, so
  /// that the last two of a row stay and can be refused.
  var taking: Int? {
    var found: Int?
    for box in sides.indices where sides[box] == 3 {
      guard let line = Self.lines[box].first(where: isFree) else { continue }
      if !Self.boxes[line].contains(where: { sides[$0] == 2 }) { return line }
      found = found ?? line
    }
    return found
  }

  /// Takes what there is, then plays safely, then gives away as little as possible.
  func careful(_ lines: [Int]) -> Int? {
    if let line = lines.first(where: takesBox) ?? lines.first(where: isSafe) { return line }
    return openings(lines).first
  }

  /// One line for each group of boxes that has to be given away, the smallest first.
  func openings(_ lines: [Int]) -> [Int] {
    var seen: Set<UInt64> = []
    var found: [(line: Int, gift: Int)] = []
    for line in lines {
      var copy = self
      guard copy.draw(line) == 0 else { continue }
      var total = 0
      while let next = copy.taking { total += copy.draw(next) }
      // Lines of the same group end in the same position.
      if seen.insert(copy.drawn).inserted { found.append((line, total)) }
    }
    return found.enumerated().sorted {
      ($0.element.gift, $0.offset) < ($1.element.gift, $1.offset)
    }.map(\.element.line)
  }

  /// Instead of taking the last two boxes of a row (or four of a ring), a player can leave them.
  /// The other one then has to take them and open the next row.
  var refusals: [Int] {
    guard gift <= 4 else { return [] }
    var found: [Int] = []
    for box in sides.indices where sides[box] == 3 {
      guard let line = Self.lines[box].first(where: isFree),
        let next = Self.boxes[line].first(where: { $0 != box }), sides[next] == 2,
        let exit = Self.lines[next].first(where: { $0 != line && isFree($0) }),
        !takesBox(exit), !found.contains(exit)
      else { continue }
      found.append(exit)
    }
    return found
  }
}

/// Looks ahead with alpha-beta search, at the moves that can make sense.
struct DotsSearch {
  private static let most = 100
  let limit: Int
  private(set) var count = 0

  init(limit: Int) { self.limit = limit }

  /// Looks one move further at a time, until the end or the limit.
  mutating func best(in position: DotsPosition, free: [Int]) -> Int? {
    var ordered = moves(in: position, free)
    guard ordered.count > 1 else { return ordered.first }
    for depth in 1...position.freeCount {
      var (best, alpha) = (ordered[0], -Self.most)
      for line in ordered {
        let score = value(of: line, in: position, depth: depth, alpha, Self.most)
        // A search that was cut short proves nothing.
        if count > limit { return ordered[0] }
        if score > alpha { (best, alpha) = (line, score) }
      }
      ordered.removeAll { $0 == best }
      ordered.insert(best, at: 0)
    }
    return ordered[0]
  }

  private func moves(in position: DotsPosition, _ free: [Int]) -> [Int] {
    // Taking a box never costs anything, except the chance to refuse the last ones.
    if let taking = position.taking { return [taking] + position.refusals }
    let safe = free.filter(position.isSafe)
    return safe.isEmpty ? position.openings(free) : safe
  }

  /// Boxes ahead at the end, for the player who draws this line.
  private mutating func value(
    of line: Int, in position: DotsPosition, depth: Int, _ alpha: Int, _ beta: Int
  ) -> Int {
    var next = position
    let taken = next.draw(line)
    // Whoever takes a box goes again.
    return taken > 0
      ? taken + search(next, depth: depth, alpha - taken, beta - taken)
      : -search(next, depth: depth - 1, -beta, -alpha)
  }

  private mutating func search(
    _ position: DotsPosition, depth: Int, _ alpha: Int, _ beta: Int
  ) -> Int {
    count += 1
    if position.freeCount == 0 || count > limit { return 0 }
    if depth <= 0 { return position.gift }
    var (best, alpha) = (-Self.most, alpha)
    for line in moves(in: position, position.free) {
      best = max(best, value(of: line, in: position, depth: depth, alpha, beta))
      alpha = max(alpha, best)
      if alpha >= beta || count > limit { break }
    }
    return best
  }
}

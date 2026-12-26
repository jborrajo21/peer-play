import GameCore

/// Steers a marble through its half of a level. Used by the tests and the practice opponent.
public enum MazeGuide {
  /// The push that rolls the marble towards the next useful place.
  public static func acceleration(
    on board: MarbleBoard, in level: MazeLevel, player: Player
  ) -> Vector {
    guard let marble = board.marble else { return .zero }
    func index(_ position: Double, _ count: Int) -> Int {
      min(max(Int(position / MarbleBoard.cellSize), 0), count - 1)
    }
    let cell = MazeHalf.Cell(
      index(marble.position.x, MazeHalf.columns), index(marble.position.y, MazeHalf.rows))
    let target = target(from: cell, on: board, in: level, player: player)
    let push = (target - marble.position) * 14 - marble.velocity * 5
    let limit = Vector(repeating: Tilt.maximumAcceleration)
    return push.clamped(lowerBound: -limit, upperBound: limit)
  }

  private static func target(
    from cell: MazeHalf.Cell, on board: MarbleBoard, in level: MazeLevel, player: Player
  ) -> Vector {
    let passages = board.half.passages.union(board.isGateOpen ? [board.half.gate] : [])
    var goals: [MazeHalf.Cell] = []
    if board.hasKey { goals.append(board.half.key) }
    if let exit = board.exit { goals.append(exit) }
    var ways = board.openings.sorted().map { MazeHalf.Cell($0, 0) }
    if player == level.firstPlayer, board.isGateOpen {
      // The way out before the gate leads back to where the marble has already been.
      let before = board.half.region(from: level.start)
      ways.sort { !before.contains($0) && before.contains($1) }
    }
    for goal in goals + ways {
      guard let next = nextCell(from: cell, to: goal, through: passages) else { continue }
      if next != cell { return MarbleBoard.centre(of: next) }
      let centre = MarbleBoard.centre(of: cell)
      return goals.contains(goal) ? centre : Vector(centre.x, -MarbleBoard.cellSize)
    }
    return MarbleBoard.centre(of: cell)
  }

  /// The first step of the only way there, or nil if there is none.
  private static func nextCell(
    from start: MazeHalf.Cell, to goal: MazeHalf.Cell, through passages: Set<MazeHalf.Passage>
  ) -> MazeHalf.Cell? {
    // Searching from the goal finds the step to take at the start.
    var (seen, open): (Set, [MazeHalf.Cell]) = ([goal], [goal])
    if start == goal { return start }
    while !open.isEmpty {
      let cell = open.removeFirst()
      for next in MazeHalf.neighbours(of: cell, through: passages)
      where seen.insert(next).inserted {
        if next == start { return cell }
        open.append(next)
      }
    }
    return nil
  }
}

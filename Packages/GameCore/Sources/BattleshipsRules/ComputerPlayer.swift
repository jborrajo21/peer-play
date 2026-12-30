import GameCore

extension BattleshipsRules: ComputerPlayable {
  public static func computerMove(
    in view: PlayerView, for player: Player, difficulty: Difficulty,
    using generator: inout SplitMix64
  ) -> Move? {
    if view.myFleet.isEmpty { return .placeFleet(Fleet.random(using: &generator)) }
    guard view.opponentIsReady, view.turn == player, view.revealedFleet == nil else { return nil }
    let fired = Set(view.myShots.map(\.cell))
    let open = Cell.all.filter { !fired.contains($0) }
    let hits = view.myShots.filter { $0.result == .hit }.map(\.cell)
    let beside = open.filter { cell in
      hits.contains { abs($0.x - cell.x) + abs($0.y - cell.y) == 1 }
    }
    let cell =
      switch difficulty {
      // Often forgets to finish a ship.
      case .easy: generator.pick(beside.isEmpty || generator.chance(0.5) ? open : beside)
      // The smallest ship covers two cells, so every second cell is enough.
      case .medium:
        generator.pick(beside)
          ?? generator.pick(open.filter { ($0.x + $0.y).isMultiple(of: 2) })
          ?? generator.pick(open)
      case .hard:
        generator.best(of: open) { [counts = waysToHit(view, hits: Set(hits))] in
          counts[$0.y * Cell.boardSize + $0.x]
        }
      }
    return cell.map { .fire($0) }
  }

  /// For every cell, in how many ways the ships that are left could lie there. Ways that explain
  /// earlier hits count much more.
  private static func waysToHit(_ view: PlayerView, hits: Set<Cell>) -> [Double] {
    var counts = [Double](repeating: 0, count: Cell.boardSize * Cell.boardSize)
    var lengths = Fleet.lengths
    for ship in view.sunkShips {
      if let index = lengths.firstIndex(of: ship.length) { lengths.remove(at: index) }
    }
    let blocked = Set(view.myShots.filter { $0.result != .hit }.map(\.cell))
    for length in lengths {
      for origin in Cell.all {
        for isVertical in [false, true] {
          let cells = Ship(origin: origin, length: length, isVertical: isVertical).cells
          guard cells.allSatisfy({ $0.isOnBoard && !blocked.contains($0) }) else { continue }
          let explained = cells.count(where: hits.contains)
          let weight = [1.0, 100, 2_000, 40_000, 800_000, 800_000][explained]
          for cell in cells where !hits.contains(cell) {
            counts[cell.y * Cell.boardSize + cell.x] += weight
          }
        }
      }
    }
    return counts
  }
}

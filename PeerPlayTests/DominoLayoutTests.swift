import CoreGraphics
import GameCore
import Testing

@testable import DominoesRules
@testable import PeerPlay

@Suite struct DominoLayoutTests {
  /// Where the half with one of the numbers is.
  private func half(_ place: DominoLayout.Place, isRight: Bool) -> CGPoint {
    let way: CGFloat = isRight ? 0.5 : -0.5
    return CGPoint(
      x: place.centre.x + place.direction.dx * way, y: place.centre.y + place.direction.dy * way)
  }

  @Test("S21-09: in 2,000 random rows, neighbours touch, nothing overlaps, and all fits the width")
  func rows() throws {
    for seed in 0..<2_000 {
      var generator = SplitMix64(seed: UInt64(seed))
      var row = DominoesRules.Row()
      var tiles = DominoesRules.Tile.all
      generator.shuffle(&tiles)
      // Some grow mostly to one side, which takes the most room.
      let toTheLeft = [0.05, 0.5, 0.95][seed % 3]
      while let index = tiles.firstIndex(where: { !row.ends(for: $0).isEmpty }) {
        let tile = tiles.remove(at: index)
        let ends = row.ends(for: tile)
        let wanted: DominoesRules.End = generator.chance(toTheLeft) ? .left : .right
        row.add(tile, at: ends.contains(wanted) ? wanted : ends[0])
      }
      let layout = DominoLayout(row)
      #expect(layout.places.count == row.tiles.count)
      #expect(layout.bounds.width <= DominoLayout.width && layout.bounds.height <= 16)
      for (index, place) in layout.places.enumerated() {
        for other in layout.places[(index + 1)...] {
          let shared = place.frame.intersection(other.frame)
          #expect(shared.isNull || shared.width < 0.01 || shared.height < 0.01, "seed \(seed)")
        }
        guard index + 1 < layout.places.count else { continue }
        let next = layout.places[index + 1]
        #expect(place.frame.insetBy(dx: -0.01, dy: -0.01).intersects(next.frame))
        // Matching numbers lie next to each other, except beside a double that lies across.
        if !row.tiles[index].tile.isDouble, !row.tiles[index + 1].tile.isDouble {
          let (a, b) = (half(place, isRight: true), half(next, isRight: false))
          #expect(abs(abs(a.x - b.x) + abs(a.y - b.y) - 1) < 0.01, "seed \(seed), \(index)")
        }
      }
    }
    #expect(DominoLayout(.init()).places.isEmpty)
  }
}

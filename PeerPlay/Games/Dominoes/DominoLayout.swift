import CoreGraphics
import DominoesRules

/// Where each domino of the row lies. It starts in the middle and winds down on the right and up
/// on the left, like on a real table. Lengths are in halves of a domino.
struct DominoLayout: Equatable {
  struct Place: Equatable {
    let centre: CGPoint
    /// From the half with the left number to the one with the right number.
    let direction: CGVector

    var isUpright: Bool { direction.dx == 0 }

    var frame: CGRect {
      let size = isUpright ? CGSize(width: 1, height: 2) : CGSize(width: 2, height: 1)
      return CGRect(
        x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width,
        height: size.height)
    }
  }

  /// The widest that a row may be.
  static let width: CGFloat = 12

  /// In the order of the row's dominoes.
  let places: [Place]
  /// Around all of them.
  let bounds: CGRect

  init(_ row: DominoesRules.Row) {
    guard row.tiles.indices.contains(row.start) else {
      (places, bounds) = ([], .zero)
      return
    }
    let first = row.tiles[row.start].tile
    let half: CGFloat = first.isDouble ? 0.5 : 1
    let middle = Place(
      centre: .zero, direction: first.isDouble ? .init(dx: 0, dy: 1) : .init(dx: 1, dy: 0))
    let right = Self.wind(row.tiles[(row.start + 1)...].map(\.tile), from: half)
    // The left side is the same, turned by half a turn. So its numbers go the other way.
    let left = Self.wind(row.tiles[..<row.start].reversed().map(\.tile), from: half).map {
      Place(centre: CGPoint(x: -$0.centre.x, y: -$0.centre.y), direction: $0.direction)
    }
    places = left.reversed() + [middle] + right
    bounds = places.reduce(middle.frame) { $0.union($1.frame) }
  }

  private static func wind(_ tiles: [DominoesRules.Tile], from start: CGFloat) -> [Place] {
    var places: [Place] = []
    var (edge, y, heading): (CGFloat, CGFloat, CGFloat) = (start, 0, 1)
    var hasTurned = false
    for tile in tiles {
      // Doubles lie across, but not next to a corner, where there is no room.
      let isAcross = tile.isDouble && !hasTurned
      let length: CGFloat = isAcross ? 1 : 2
      if (edge + heading * length) * heading > width / 2 - 1 {
        places.append(
          Place(
            centre: CGPoint(x: edge + heading / 2, y: y + 0.5), direction: .init(dx: 0, dy: 1)))
        edge += heading
        (y, heading, hasTurned) = (y + 2, -heading, true)
      } else {
        places.append(
          Place(
            centre: CGPoint(x: edge + heading * length / 2, y: y),
            direction: isAcross ? .init(dx: 0, dy: 1) : .init(dx: heading, dy: 0)))
        edge += heading * length
        hasTurned = false
      }
    }
    return places
  }
}

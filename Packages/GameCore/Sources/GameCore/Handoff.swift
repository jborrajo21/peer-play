/// Something that leaves one phone over the shared edge and appears on the other.
///
/// The phones lie top edge to top edge, so each sees the other's half turned around.
public struct Handoff: Codable, Equatable, Sendable {
  public let id: Int
  /// Where it crossed, from 0 to 1 along the edge.
  public let x: Double
  /// In widths per second. Down the screen, away from the edge, is positive `vy`.
  public let vx: Double
  public let vy: Double

  public init(id: Int, x: Double, vx: Double, vy: Double) {
    (self.id, self.x, self.vx, self.vy) = (id, x, vx, vy)
  }

  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    id = try values.decode(Int.self, forKey: .id)
    x = try values.decode(Double.self, forKey: .x)
    vx = try values.decode(Double.self, forKey: .vx)
    vy = try values.decode(Double.self, forKey: .vy)
    guard (0...1).contains(x), vx.isFinite, vy.isFinite else {
      throw DecodingError.dataCorruptedError(
        forKey: .x, in: values, debugDescription: "Not on the shared edge")
    }
  }

  /// The same crossing as the other phone sees it.
  public var mirrored: Handoff { Handoff(id: id, x: 1 - x, vx: -vx, vy: -vy) }
}

public enum HandoffError: Error {
  case missing
}

/// Numbers the handoffs of both phones in one sequence, so that each counts exactly once.
public struct HandoffLedger: Equatable, Sendable {
  private var last = 0

  public init() {}

  /// Starts a new round. Everything sent before it is too old from now on.
  public mutating func begin(round: Int) { last = round &* 1_000_000 }

  /// The ID for something about to leave this phone.
  public mutating func nextID() -> Int {
    last &+= 1
    return last
  }

  /// Whether this is the next handoff, and not a copy or an old one.
  ///
  /// Throws if handoffs are missing. Ignoring that would leave neither phone with the puck, but
  /// after an error the phones connect again and start a new round.
  public mutating func accept(_ handoff: Handoff) throws -> Bool { try accept(id: handoff.id) }

  public mutating func accept(id: Int) throws -> Bool {
    guard id <= last &+ 1 else { throw HandoffError.missing }
    guard id == last &+ 1 else { return false }
    last = id
    return true
  }
}

/// Two opposites, with everything in between.
///
/// Sent as its number. Decoding refuses any that does not exist.
public struct Scale: Codable, Hashable, Sendable {
  public let index: Int
  public var left: String { Self.ends[index].0 }
  public var right: String { Self.ends[index].1 }

  init(index: Int) { self.index = index }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    index = try container.decode(Int.self)
    guard Self.ends.indices.contains(index) else {
      throw DecodingError.dataCorruptedError(in: container, debugDescription: "No such scale")
    }
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(index)
  }

  /// The one that needs the most space.
  public static let longest = all.max {
    $0.left.count + $0.right.count < $1.left.count + $1.right.count
  }!

  static let all = ends.indices.map(Scale.init)

  /// New ones go to the end, so that saved games keep theirs.
  private static let ends: [(String, String)] = [
    ("Freezing", "Boiling"), ("Tiny", "Huge"), ("Slow", "Fast"), ("Cheap", "Expensive"),
    ("Quiet", "Loud"), ("Boring", "Exciting"), ("Harmless", "Dangerous"), ("Soft", "Hard"),
    ("Easy to spell", "Hard to spell"), ("Useless", "Useful"), ("Old-fashioned", "Modern"),
    ("Bad smell", "Good smell"), ("Snack", "Meal"), ("For children", "For adults"),
    ("Ugly", "Beautiful"), ("Easy to learn", "Hard to learn"), ("Light", "Heavy"),
    ("Relaxing", "Stressful"), ("Rare", "Common"), ("Unhealthy", "Healthy"),
    ("Sad song", "Happy song"), ("Needs no luck", "Pure luck"), ("Indoors", "Outdoors"),
    ("Dry", "Wet"), ("Not scary", "Terrifying"), ("Underrated", "Overrated"),
    ("Morning", "Night"), ("Summer", "Winter"), ("Simple", "Complicated"),
    ("Bad gift", "Great gift"), ("Bad superpower", "Great superpower"),
    ("Casual", "Formal"), ("Short-lived", "Lasts for ever"), ("Natural", "Artificial"),
    ("Forgettable", "Unforgettable"), ("Bad first date", "Perfect first date"),
    ("Mild", "Spicy"), ("Sour", "Sweet"), ("A want", "A need"), ("A job", "A hobby"),
    ("Villain", "Hero"), ("Unknown", "World-famous"), ("Sleepy animal", "Lively animal"),
    ("Bad pet", "Great pet"), ("Hard to carry", "Easy to carry"), ("Fragile", "Unbreakable"),
    ("Not a sandwich", "A sandwich"), ("Bad habit", "Good habit"), ("Rough", "Smooth"),
    ("Tastes bad", "Tastes great"), ("Waste of time", "Worth every minute"),
    ("Silly", "Serious"), ("Book is better", "Film is better"), ("Near", "Far away"),
    ("Few people do it", "Everybody does it"), ("Fiction", "Fact"), ("Rude", "Polite"),
    ("Low-tech", "High-tech"), ("Eat with hands", "Eat with cutlery"), ("Plain", "Colourful"),
  ]
}

/// A place on the dial, from 0 at the left end to 100 at the right end.
///
/// Decoding refuses any other.
public struct Place: Codable, Hashable, Sendable {
  public static let range = 0...100
  public let value: Int

  /// The nearest place on the dial.
  public init(_ value: Int) {
    self.value = min(max(value, Self.range.lowerBound), Self.range.upperBound)
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    value = try container.decode(Int.self)
    guard Self.range.contains(value) else {
      throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not on the dial")
    }
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(value)
  }
}

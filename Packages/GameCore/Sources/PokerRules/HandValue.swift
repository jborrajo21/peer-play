import GameCore

/// How strong the best five of up to seven cards are.
public struct HandValue: Codable, Equatable, Comparable, Sendable {
  public enum Category: Int, Codable, CaseIterable, Sendable {
    case highCard, pair, twoPair, threeOfAKind, straight, flush, fullHouse, fourOfAKind,
      straightFlush
  }

  public let category: Category
  /// The ranks that decide between hands of one category, four bits each, most important first.
  let ranks: Int

  public static func < (left: HandValue, right: HandValue) -> Bool {
    (left.category.rawValue, left.ranks) < (right.category.rawValue, right.ranks)
  }

  public init(best cards: [Card]) {
    // Bit n of a mask is set if there is a card of rank n.
    var bySuit = SIMD4<UInt16>()
    var counts = SIMD16<UInt8>()
    for card in cards {
      bySuit[card.suit.index] |= 1 << card.rank.rawValue
      counts[card.rank.rawValue] += 1
    }
    let all = bySuit[0] | bySuit[1] | bySuit[2] | bySuit[3]
    let flush = (0..<4).lazy.map { bySuit[$0] }.first { $0.nonzeroBitCount >= 5 }

    var (pairs, triples, quads) = (UInt16(0), UInt16(0), UInt16(0))
    for rank in 2...14 {
      switch counts[rank] {
      case 2: pairs |= 1 << rank
      case 3: triples |= 1 << rank
      case 4...: quads |= 1 << rank
      default: break
      }
    }

    if let flush, let high = Self.straight(in: flush) {
      (category, ranks) = (.straightFlush, high)
    } else if quads != 0 {
      let four = Self.top(1, of: quads)
      (category, ranks) = (.fourOfAKind, four << 4 | Self.top(1, of: all & ~(1 << four)))
    } else if triples != 0, pairs != 0 || triples.nonzeroBitCount > 1 {
      let three = Self.top(1, of: triples)
      let two = Self.top(1, of: (pairs | triples) & ~(1 << three))
      (category, ranks) = (.fullHouse, three << 4 | two)
    } else if let flush {
      (category, ranks) = (.flush, Self.top(5, of: flush))
    } else if let high = Self.straight(in: all) {
      (category, ranks) = (.straight, high)
    } else if triples != 0 {
      (category, ranks) = (
        .threeOfAKind, Self.top(1, of: triples) << 8 | Self.top(2, of: all & ~triples)
      )
    } else if pairs.nonzeroBitCount > 1 {
      let two = Self.top(2, of: pairs)
      let rest = all & ~(1 << (two >> 4)) & ~(1 << (two & 15))
      (category, ranks) = (.twoPair, two << 4 | Self.top(1, of: rest))
    } else if pairs != 0 {
      (category, ranks) = (.pair, Self.top(1, of: pairs) << 12 | Self.top(3, of: all & ~pairs))
    } else {
      (category, ranks) = (.highCard, Self.top(5, of: all))
    }
  }

  /// The highest ranks of a mask, four bits each.
  private static func top(_ count: Int, of mask: UInt16) -> Int {
    var (mask, result) = (mask, 0)
    for _ in 0..<count {
      let rank = mask == 0 ? 0 : 15 - mask.leadingZeroBitCount
      result = result << 4 | rank
      mask &= ~(1 << rank)
    }
    return result
  }

  /// The highest card of the best straight. The ace also counts as one.
  private static func straight(in mask: UInt16) -> Int? {
    let mask = mask | (mask >> 14 & 1) << 1
    return (5...14).last { high in mask >> (high - 4) & 0b11111 == 0b11111 }
  }
}

extension Suit {
  fileprivate var index: Int {
    switch self {
    case .clubs: 0
    case .diamonds: 1
    case .hearts: 2
    case .spades: 3
    }
  }
}

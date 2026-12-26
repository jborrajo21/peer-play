import GameCore
import Testing

@testable import PokerRules

/// Reads cards like "Ah Td 2c".
func cards(_ text: String) -> [Card] {
  text.split(separator: " ").map { word in
    let ranks = Array("23456789TJQKA")
    let suits: [Character: Suit] = ["c": .clubs, "d": .diamonds, "h": .hearts, "s": .spades]
    return Card(Rank(rawValue: ranks.firstIndex(of: word.first!)! + 2)!, of: suits[word.last!]!)
  }
}

@Test("S8-01: all 2,598,960 hands of five fall into the right category")
func categories() {
  let deck = Card.deck
  var counts = [HandValue.Category: Int]()
  var hand = Array(deck.prefix(5))
  for a in 0..<48 {
    hand[0] = deck[a]
    for b in (a + 1)..<49 {
      hand[1] = deck[b]
      for c in (b + 1)..<50 {
        hand[2] = deck[c]
        for d in (c + 1)..<51 {
          hand[3] = deck[d]
          for e in (d + 1)..<52 {
            hand[4] = deck[e]
            counts[HandValue(best: hand).category, default: 0] += 1
          }
        }
      }
    }
  }
  #expect(
    counts == [
      .straightFlush: 40, .fourOfAKind: 624, .fullHouse: 3_744, .flush: 5_108,
      .straight: 10_200, .threeOfAKind: 54_912, .twoPair: 123_552, .pair: 1_098_240,
      .highCard: 1_302_540,
    ])
}

@Test("S8-02: the best five of seven match trying all 21 combinations")
func bestOfSeven() {
  var generator = SplitMix64(seed: 8)
  var seen = Set<Int>()
  for _ in 0..<100_000 {
    // Few ranks or suits now and then, for hands that are rare otherwise.
    var deck = Card.deck
    switch generator.next(below: 4) {
    case 0: deck = deck.filter { $0.suit == .hearts || $0.rank >= .queen }
    case 1: deck = deck.filter { $0.rank <= .five || $0.rank == .ace }
    default: break
    }
    generator.shuffle(&deck)
    let seven = Array(deck.prefix(7))
    var best: HandValue?
    for skipped in 0..<7 {
      for other in (skipped + 1)..<7 {
        let five = seven.indices.filter { $0 != skipped && $0 != other }.map { seven[$0] }
        let value = HandValue(best: five)
        best = best.map { max($0, value) } ?? value
      }
    }
    let value = HandValue(best: seven)
    seen.insert(value.category.rawValue)
    if value != best {
      Issue.record("\(seven) gives \(value), not \(String(describing: best))")
      return
    }
  }
  #expect(seen.count == 9)
}

@Test("S8-03: ace-low straights and kickers are ordered correctly")
func ordering() {
  // Strongest first; hands on one line are equal.
  let ranking = [
    ["Ah Kh Qh Jh Th"],
    ["6d 5d 4d 3d 2d"],
    ["5c 4c 3c 2c Ac", "5s 4s 3s 2s As"],
    ["2c 2d 2h 2s Ac"],
    ["2c 2d 2h 2s 3c"],
    ["3c 3d 3h Ac Ad"],
    ["3c 3d 3h 2c 2d"],
    ["2c 2d 2h Ac Ad"],
    ["Ac Qc 9c 5c 4c"],
    ["Ac Qc 9c 5c 3c"],
    ["Ac Kd Qh Js Tc"],
    ["6c 5d 4h 3s 2c"],
    ["5c 4d 3h 2s Ac", "5d 4d 3h 2s As"],
    ["7c 7d 7h Ks 3c"],
    ["7c 7d 7h Ks 2c"],
    ["Ac Ad 2h 2s 3c"],
    ["Kc Kd Qh Qs Ac"],
    ["Kc Kd Qh Qs Jc", "Kh Ks Qc Qd Jh"],
    ["Ac Ad Kh Qs 3c"],
    ["Ac Ad Kh Qs 2c"],
    ["Ac Kd Qh Js 9c", "Ad Kc Qs Jh 9d"],
    ["Ac Kd Qh Js 8c"],
    ["7c 5d 4h 3s 2c"],
  ]
  let values = ranking.map { $0.map { HandValue(best: cards($0)) } }
  for (index, group) in values.enumerated() {
    #expect(group.allSatisfy { $0 == group[0] })
    for weaker in values.dropFirst(index + 1) {
      #expect(group[0] > weaker[0], "\(ranking[index]) should beat \(weaker)")
    }
  }
  // Queen, king, ace, two, three is not a straight.
  #expect(HandValue(best: cards("Qc Kd Ah 2s 3c")).category == .highCard)
}

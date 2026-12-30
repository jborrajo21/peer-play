import Testing

@testable import GameCore

@Test("S0-04: SplitMix64 matches the reference outputs for seed 0")
func splitMixReference() {
  var generator = SplitMix64(seed: 0)
  #expect(generator.next() == 0xE220_A839_7B1D_CDAF)
  #expect(generator.next() == 0x6E78_9E6A_A1B9_65F4)
  #expect(generator.next() == 0x06C4_5D18_8009_454F)
}

@Test("S0-05: a seeded shuffle matches its golden value and keeps every item")
func goldenShuffle() {
  var generator = SplitMix64(seed: 42)
  var items = Array(0..<52)
  generator.shuffle(&items)
  let golden = [
    6, 28, 12, 39, 40, 0, 26, 25, 22, 4, 46, 36, 27,
    42, 31, 17, 14, 43, 18, 13, 19, 1, 33, 7, 16, 32,
    51, 48, 29, 15, 35, 49, 3, 44, 45, 41, 20, 24, 47,
    38, 30, 5, 50, 21, 23, 11, 2, 34, 37, 8, 10, 9,
  ]
  #expect(items == golden)
  #expect(items.sorted() == Array(0..<52))
}

@Test func boundedValuesCoverTheRange() {
  var generator = SplitMix64(seed: 7)
  var seen = Set<Int>()
  for _ in 0..<1_000 { seen.insert(generator.next(below: 6)) }
  #expect(seen == Set(0..<6))
}

@Test func shufflingFewerThanTwoItemsDoesNothing() {
  var generator = SplitMix64(seed: 1)
  var items = [5]
  generator.shuffle(&items)
  #expect(items == [5])
  #expect(generator == SplitMix64(seed: 1))
}

@Test func thereAreElevenGamesWithDistinctTitles() {
  #expect(Set(Game.allCases.map(\.title)).count == 11)
}

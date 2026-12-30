import GameCore
import Testing

@Test("Chance is spread evenly and never outside its limits")
func fractions() {
  var generator = SplitMix64(seed: 1)
  let values = (0..<10_000).map { _ in generator.fraction() }
  #expect(values.allSatisfy { (0..<1).contains($0) })
  #expect(abs(values.reduce(0, +) / 10_000 - 0.5) < 0.02)
  let errors = (0..<10_000).map { _ in generator.error(3) }
  #expect(errors.allSatisfy { abs($0) <= 3 } && errors.contains { $0 > 2 })
  #expect(abs(errors.reduce(0, +) / 10_000) < 0.1)
  #expect(abs((0..<10_000).filter { _ in generator.chance(0.3) }.count - 3_000) < 200)
}

@Test("The best item wins, and chance decides between equals")
func best() {
  var generator = SplitMix64(seed: 1)
  #expect(generator.best(of: [3, 9, 4]) { Double($0) } == 9)
  let equals = Set((0..<50).compactMap { _ in generator.best(of: [1, 2, 3]) { $0 > 1 ? 1 : 0 } })
  #expect(equals == [2, 3])
  #expect(generator.best(of: [Int]()) { Double($0) } == nil && generator.pick([Int]()) == nil)
}

import Foundation
import GameCore
import Testing

@testable import ReactorRules

private let playable = [ReactorLevel.one, .two, .three]

private func encoded(_ value: some Encodable) throws -> String {
  let encoder = JSONEncoder()
  encoder.outputFormatting = .sortedKeys
  return String(decoding: try encoder.encode(value), as: UTF8.self)
}

/// Every answer that could be given to a module.
private func answers(to module: ReactorModule) -> [ReactorAnswer] {
  switch module {
  case .switchboard:
    (0..<32).map { bits in .switches((0..<5).map { bits >> $0 & 1 == 1 }) }
  case .pulse: ReactorManual.numbers.map { .number($0) }
  case .level: stride(from: -45.0, through: 45, by: 5).map { .angle($0) }
  case .twoKey: ReactorKey.allCases.map { .key($0) }
  }
}

private func solution(of index: Int, in reactor: Reactor) -> ReactorAnswer {
  let manual = ReactorManual(seed: reactor.manualSeed, level: reactor.level)
  return answers(to: reactor.modules[index]).first {
    Reactor.isCorrect(
      $0, for: reactor.modules[index], serial: reactor.serial, manual: manual)
  }!
}

/// Gives the solution, or a wrong answer where there is one.
private func answer(_ index: Int, in reactor: inout Reactor, correctly: Bool = true) {
  let right = solution(of: index, in: reactor)
  let chosen = correctly ? right : answers(to: reactor.modules[index]).first { $0 != right }!
  switch chosen {
  case .switches, .number: reactor.submit(chosen, to: index)
  case .angle(let angle): for _ in 0..<20 { reactor.hold(angle, at: index, for: 0.1) }
  case .key(let key):
    reactor.pressKey(key, at: index, time: 10)
    reactor.expertPressedKey(time: 10.1)
  }
}

@Test("S11-01: 10,000 seed pairs per level give exactly one solution per module")
func uniqueSolutions() {
  var generator = SplitMix64(seed: 111)
  for level in playable {
    var rulesUsed = Set<Int>()
    for _ in 0..<10_000 {
      let (manualSeed, moduleSeed) = (generator.next(), generator.next())
      let manual = ReactorManual(seed: manualSeed, level: level)
      let reactor = Reactor(level: level, manualSeed: manualSeed, moduleSeed: moduleSeed)
      #expect(reactor.modules.count == level.moduleCount)
      for module in reactor.modules {
        let count = answers(to: module).count {
          Reactor.isCorrect($0, for: module, serial: reactor.serial, manual: manual)
        }
        if count != 1 {
          Issue.record("\(count) solutions for \(module) with seeds \(manualSeed), \(moduleSeed)")
          return
        }
        if case .switchboard(let colours) = module {
          rulesUsed.insert(
            manual.switchRules.firstIndex {
              $0.condition.matches(colours, serial: reactor.serial)
            }!)
        }
      }
    }
    // Every rule matters at some time, down to the last.
    #expect(rulesUsed.count == level.switchRules + 1)
  }
  let sizes = playable.map { [$0.moduleCount, $0.switchRules, $0.pulses, $0.lamps] }
  for (easier, harder) in zip(sizes, sizes.dropFirst()) {
    #expect(zip(easier, harder).allSatisfy { $0 < $1 })
  }
  #expect(playable.compactMap(\.seconds) == [180, 160, 140] && Reactor.maximumStrikes == 3)
  #expect(ReactorLevel.one.moduleCount == 3)
}

@Test("S11-02: fixed seeds give the stored manuals")
func golden() throws {
  #expect(ReactorManual.generatorVersion == 1)
  #expect(try encoded(ReactorManual(seed: 1, level: .one)) == goldenManual)
  let checksums = try ReactorLevel.allCases.flatMap { level in
    try (1...3).map { seed in
      try encoded(ReactorManual(seed: seed, level: level)).utf8
        .reduce(UInt64(0xCBF2_9CE4_8422_2325)) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
    }
  }
  #expect(checksums == goldenManualChecksums)
}

@Test("S11-04: the operator's data does not depend on the manual")
func operatorView() throws {
  var generator = SplitMix64(seed: 114)
  for level in ReactorLevel.allCases {
    for _ in 0..<200 {
      let moduleSeed = generator.next()
      let views = try (0..<3).map { _ in
        try encoded(
          Reactor(level: level, manualSeed: generator.next(), moduleSeed: moduleSeed)
            .operatorView)
      }
      #expect(Set(views).count == 1)
      let reactor = Reactor(level: level, manualSeed: 987_654_321, moduleSeed: moduleSeed)
      let text = try encoded(reactor.operatorView)
      #expect(!text.contains("987654321") && !text.contains("\(moduleSeed)"))
    }
  }

  // Nor does it while an angle is being held, whether that is the right one or not.
  var angles = Set<Int>()
  for angle in stride(from: -45, through: 45, by: 3) {
    let rounds = (0..<20).map { Reactor(level: .tutorial, manualSeed: $0, moduleSeed: 6) }
    var views = Set<String>()
    for var round in rounds {
      for _ in 0..<19 { round.hold(Double(angle), at: 2, for: 0.1) }
      views.insert(try encoded(round.operatorView))
      if case .angle(let target) = solution(of: 2, in: round) { angles.insert(Int(target)) }
    }
    #expect(views.count == 1)
  }
  #expect(angles.count > 5)
}

@Test("S11-05: wrong answers are strikes, and the third or no time left loses")
func strikesAndTime() {
  for level in playable {
    var won = Reactor(level: level, manualSeed: 1, moduleSeed: 2)
    for index in won.modules.indices {
      #expect(!won.isOver)
      answer(index, in: &won)
      #expect(won.solved.count == index + 1 && won.strikes == 0)
    }
    #expect(won.isWon && !won.isLost)
    won.advance(by: 1_000)
    #expect(won.isWon)

    var lost = Reactor(level: level, manualSeed: 1, moduleSeed: 2)
    let index = lost.modules.firstIndex { $0 != .level }!
    for strike in 1...3 {
      #expect(!lost.isOver)
      answer(index, in: &lost, correctly: false)
      #expect(lost.strikes == strike && lost.solved.isEmpty)
    }
    #expect(lost.isLost && !lost.isWon)
    // Nothing counts any more.
    answer(index, in: &lost)
    #expect(lost.solved.isEmpty && lost.isLost)

    var late = Reactor(level: level, manualSeed: 1, moduleSeed: 2)
    late.advance(by: level.seconds! - 0.5)
    #expect(!late.isOver)
    late.advance(by: 0.5)
    #expect(late.isLost && late.secondsLeft == 0)
  }

  // Each kind of module that can be answered wrongly gives a strike.
  var tutorial = Reactor(level: .tutorial, manualSeed: 5, moduleSeed: 6)
  for index in [0, 1, 3] { answer(index, in: &tutorial, correctly: false) }
  #expect(tutorial.strikes == 3 && !tutorial.isOver && tutorial.secondsLeft == nil)
  // Answers of the wrong kind or to missing modules do nothing.
  let before = tutorial
  tutorial.submit(.angle(0), to: 2)
  tutorial.submit(.number(1), to: 9)
  tutorial.pressKey(.a, at: 0, time: 1)
  #expect(tutorial == before)
  for index in 0..<4 { answer(index, in: &tutorial) }
  #expect(tutorial.isWon)
}

@Test("S11-06: the angle must stay within 3 degrees for 2 seconds")
func holdingTheAngle() {
  func reactor() -> Reactor { Reactor(level: .tutorial, manualSeed: 5, moduleSeed: 6) }
  guard case .angle(let target) = solution(of: 2, in: reactor()) else { return }
  func hold(_ steps: [(Double, Double)]) -> Bool {
    var state = reactor()
    for (offset, seconds) in steps {
      for _ in 0..<Int((seconds * 100).rounded()) {
        state.hold(target + offset, at: 2, for: 0.01)
      }
    }
    strikes = state.strikes
    return state.solved.contains(2)
  }
  var strikes = 0
  #expect(hold([(0, 2)]) && hold([(3, 2)]) && hold([(-3, 2)]))
  #expect(hold([(-2.9, 1), (2.9, 1)]))
  #expect(!hold([(0, 1.95)]) && strikes == 0)
  // Holding a wrong angle as long is a wrong answer, but moving on in time is not.
  #expect(!hold([(3.1, 2)]) && strikes == 1)
  #expect(!hold([(-3.1, 4)]) && strikes == 2)
  #expect(!hold([(10, 1.9), (20, 1.9), (30, 1.9)]) && strikes == 0)
  // Leaving for a moment starts the two seconds again.
  #expect(!hold([(0, 1.9), (3.1, 0.01), (0, 1.9)]))
  #expect(hold([(0, 1.9), (3.1, 0.01), (0, 2)]) && strikes == 0)

  // Turning slowly through all angles loses instead of finding the right one.
  for speed in [1.0, 2, 2.9, 3.1, 5] {
    for seed in UInt64(0)..<40 {
      var state = Reactor(level: .three, manualSeed: seed, moduleSeed: seed + 100)
      let level = state.modules.firstIndex(of: .level)!
      guard case .angle(let target) = solution(of: level, in: state), target > -20 else { continue }
      var angle = -50.0
      while angle < 50 {
        state.hold(angle, at: level, for: 0.01)
        angle += speed / 100
      }
      #expect(!state.solved.contains(level), "speed \(speed), seed \(seed)")
    }
  }
}

@Test("S11-07: with 0 to 200 ms delay, 400 ms apart is accepted and 600 ms is not")
func keysTogether() {
  var generator = SplitMix64(seed: 117)
  enum Delay {
    case fixed(Double, Double)
    case random
  }
  let delays: [Delay] = [
    .fixed(0, 0), .fixed(0.2, 0.2), .fixed(0, 0.19), .fixed(0.19, 0), .fixed(0.05, 0.12),
    .random, .random, .random, .random, .random,
  ]
  for (number, delay) in delays.enumerated() {
    for gap in [-0.6, -0.4, 0, 0.4, 0.6] {
      // The expert's phone started at another time, so its clock shows something else.
      let ahead = Double(generator.next(below: 100_000)) - 50_000
      func travel(_ isThere: Bool) -> Double {
        switch delay {
        case .fixed(let there, let back): isThere ? there : back
        case .random: Double(generator.next(below: 201)) / 1_000
        }
      }
      var comparison = ClockComparison()
      #expect(comparison.local(1) == nil)
      for second in 0..<10 {
        let sent = 100 + Double(second)
        let arrived = sent + travel(true)
        comparison.add(sent: sent, answered: arrived + ahead, received: arrived + travel(false))
      }
      var reactor = Reactor(level: .tutorial, manualSeed: 5, moduleSeed: 6)
      guard case .key(let key) = solution(of: 3, in: reactor) else { return }
      let expert = comparison.local(200 + gap + ahead)!
      // Messages can arrive before or after the operator's own press.
      if number.isMultiple(of: 2) {
        reactor.pressKey(key, at: 3, time: 200)
        reactor.expertPressedKey(time: expert)
      } else {
        reactor.expertPressedKey(time: expert)
        reactor.pressKey(key, at: 3, time: 200)
      }
      #expect(reactor.solved.contains(3) == (abs(gap) < 0.5), "\(delay), \(gap)")
      #expect(reactor.strikes == 0)
      // After a miss, both can simply try again.
      reactor.pressKey(key, at: 3, time: 210)
      reactor.expertPressedKey(time: 210.2)
      #expect(reactor.solved.contains(3))
    }
  }
}

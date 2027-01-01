import Foundation
import GameCore
import ReactorRules
import Testing

@testable import PeerKit

/// The seeds that both phones of a test use, and a clock for each. Those started at different
/// times, so they show something else.
@MainActor
private final class Bench {
  var seeds: [UInt64]
  var time = 1_000.0
  var ahead = [Player.host: 0.0, .guest: 7_000]
  /// How often a phone has looked at its clock.
  private(set) var reads = 0

  init(seeds: [UInt64]) { self.seeds = seeds }

  func definition(for player: Player) -> GameDefinition { .reactor(tools(for: player)) }
  func tools(for player: Player) -> ReactorMatch.Tools {
    .init(
      randomSeed: { self.seeds.isEmpty ? 0 : self.seeds.removeFirst() },
      now: {
        self.reads += 1
        return self.time + self.ahead[player]!
      })
  }
}

/// Finds the right answer by trying all of them, which no player could do.
@MainActor
private func solve(_ index: Int, of match: ReactorMatch, correctly: Bool = true) {
  guard let reactor = match.reactor else { return }
  let manual = ReactorManual(seed: reactor.manualSeed, level: reactor.level)
  let module = reactor.modules[index]
  func pick(_ answers: [ReactorAnswer]) -> ReactorAnswer {
    answers.first {
      Reactor.isCorrect($0, for: module, serial: reactor.serial, manual: manual) == correctly
    }!
  }
  switch module {
  case .switchboard:
    match.submit(
      pick((0..<32).map { bits in .switches((0..<5).map { bits >> $0 & 1 == 1 }) }), to: index)
  case .pulse: match.submit(pick(ReactorManual.numbers.map { .number($0) }), to: index)
  case .level:
    guard case .angle(let angle) = pick(stride(from: -45, through: 45, by: 5).map { .angle($0) })
    else { return }
    for _ in 0..<20 { match.hold(angle, at: index, for: 0.1) }
  case .twoKey:
    guard case .key(let key) = pick(ReactorKey.allCases.map { .key($0) }) else { return }
    match.pressKey(key, at: index)
  }
}

@MainActor
private struct Pair {
  let meeting = Meeting()
  let bench: Bench
  var host: Phone
  var guest: Phone

  init(seeds: [UInt64] = [1, 2], operator first: Player) async throws {
    bench = Bench(seeds: seeds)
    let host = try Phone(
      .host, at: meeting, first: first, definitions: [bench.definition(for: .host)])
    let guest = try Phone(
      .guest, at: meeting, first: first, definitions: [bench.definition(for: .guest)])
    (self.host, self.guest) = (host, guest)
    host.session.start()
    guest.session.start()
    try #require(await eventually { host.session.status == .connected })
    host.session.startMatch(of: .reactor)
    try #require(await eventually { guest.session.match != nil })
  }

  var matches: [ReactorMatch] {
    [host, guest].compactMap { $0.session.match as? ReactorMatch }
  }
  var operating: ReactorMatch { matches.first { $0.isOperator }! }
  var expert: ReactorMatch { matches.first { !$0.isOperator }! }

  func untilRunning() async throws {
    try #require(
      await eventually { matches.count == 2 && matches.allSatisfy { $0.isRunning } })
  }

  /// Lets both sessions feel time pass, and the clocks be compared.
  func tick(_ seconds: Double) {
    bench.time += seconds
    for phone in [host, guest] { phone.session.tick(.seconds(seconds)) }
  }
}

@MainActor @Suite struct ReactorTests {
  @Test("S11-05: solving everything wins, and three wrong answers lose, for both players")
  func winAndLose() async throws {
    for first in Player.pair {
      let pair = try await Pair(seeds: [1, 2, 3, 4], operator: first)
      pair.operating.start(.two)
      try await pair.untilRunning()
      #expect(pair.expert.operatorView == nil && pair.operating.manual == nil)
      #expect(pair.expert.manual == ReactorManual(seed: 1, level: .two))
      let modules = pair.operating.reactor!.modules
      for (index, module) in modules.enumerated() {
        solve(index, of: pair.operating)
        guard case .twoKey = module else { continue }
        // The clocks have to be compared once before the keys can count.
        #expect(!pair.operating.reactor!.solved.contains(index))
        pair.tick(1)
        try await Task.sleep(for: .milliseconds(100))
        solve(index, of: pair.operating)
        pair.expert.pressExpertKey()
        try #require(
          await eventually { pair.operating.reactor!.solved.contains(index) })
      }
      try #require(await eventually { pair.matches.allSatisfy { $0.outcome == .teamWin } })

      // The other player operates next, and gives three wrong answers.
      let id = pair.operating.id
      pair.guest.session.rematch()
      try #require(
        await eventually {
          pair.matches.count == 2 && pair.matches.allSatisfy { $0.id != id }
        })
      #expect(pair.operating.me == first.other)
      pair.operating.start(.one)
      try await pair.untilRunning()
      let index = pair.operating.reactor!.modules.firstIndex {
        if case .switchboard = $0 { true } else if case .pulse = $0 { true } else { false }
      }!
      for _ in 0..<3 { solve(index, of: pair.operating, correctly: false) }
      try #require(await eventually { pair.matches.allSatisfy { $0.outcome == .teamLoss } })
    }
  }

  @Test("S11-03: leak test, nothing sent to the expert depends on the modules")
  func leaks() async throws {
    var seenModules = Set<String>()
    var sent = Set<[Data]>()
    for moduleSeed in 1...300 {
      var messages: [Data] = []
      let bench = Bench(seeds: [77, UInt64(moduleSeed)])
      let match = ReactorMatch(
        id: UUID(), firstPlayer: .host, me: .host,
        channel: MatchChannel(
          send: { _, data in messages.append(data) }, save: {}, outcomeChanged: {}),
        tools: bench.tools(for: .host))
      func receive(_ message: ReactorMatch.Message) throws {
        try match.receive(.event, JSONEncoder().encode(message))
      }
      match.start(.three)
      try receive(.ready)
      seenModules.insert("\(match.reactor!.modules) \(match.reactor!.serial)")
      // Solve one module, fail at another and press a key, with time passing in between.
      for step in 0..<20 {
        bench.time += 1
        match.tick(.seconds(1))
        try receive(.clockAnswer(sent: bench.time, answered: bench.time + 5))
        if step == 3 { solve(0, of: match) }
        if step == 5 { solve(1, of: match, correctly: false) }
        if step == 7 { try receive(.key(pressed: bench.time + 5)) }
      }
      match.disconnected()
      match.connected()
      try receive(.ready)
      #expect(match.outcome == nil && match.reactor!.solved.count <= 1)
      // JSON objects have no fixed order of keys.
      sent.insert(
        try messages.map {
          try JSONSerialization.data(
            withJSONObject: JSONSerialization.jsonObject(with: $0), options: .sortedKeys)
        })
      let text = messages.map { String(decoding: $0, as: UTF8.self) }.joined()
      #expect(!text.contains("moduleSeed") && !text.contains(match.reactor!.serial.text))
    }
    #expect(seenModules.count == 300)
    #expect(sent.count == 1 && sent.first!.count > 20)
  }

  @Test("S11-02: a different generator version is refused at the start")
  func versions() async throws {
    let messages = Outbox()
    func match(_ me: Player, version: Int) -> ReactorMatch {
      var tools = ReactorMatch.Tools()
      tools.generatorVersion = version
      return ReactorMatch(
        id: UUID(), firstPlayer: .host, me: me,
        channel: MatchChannel(
          send: { messages.sent.append(($0, $1)) }, save: {}, outcomeChanged: {}),
        tools: tools)
    }
    for (version, isSame) in [(1, true), (2, false)] {
      messages.sent = []
      let (operating, expert) = (match(.host, version: 1), match(.guest, version: version))
      operating.start(.one)
      for receiver in [expert, operating] {
        let (kind, data) = messages.sent.removeFirst()
        try receiver.receive(kind, data)
      }
      for match in [operating, expert] {
        #expect(match.isRefused == !isSame && match.isRunning == isSame)
      }
      #expect((expert.manual != nil) == isSame && (operating.operatorView != nil) == isSame)
    }
  }

  private final class Outbox { var sent: [(Envelope.Kind, Data)] = [] }

  @Test("S11-08: a disconnect pauses the timer and hides the modules")
  func disconnects() async throws {
    for first in Player.pair {
      var pair = try await Pair(operator: first)
      pair.operating.start(.one)
      try await pair.untilRunning()
      pair.tick(10)
      #expect(pair.operating.operatorView?.secondsLeft == 170)
      #expect(pair.operating.operatorView?.items.count == 3)

      pair.meeting.isBlocked = true
      pair.meeting.drop()
      try #require(await eventually { pair.matches.allSatisfy { !$0.isRunning } })
      let match = pair.operating
      #expect(match.operatorView == nil)
      pair.tick(60)
      solve(0, of: match)
      #expect(match.reactor?.secondsLeft == 170 && match.reactor?.solved.isEmpty == true)

      pair.meeting.isBlocked = false
      try await pair.untilRunning()
      #expect(match.operatorView?.secondsLeft == 170)

      // The operator's app is closed and opened again, on whichever phone that is.
      let old = first == .host ? pair.host : pair.guest
      let identity = old.session.me
      old.session.appEnteredBackground()
      let reactor = match.reactor
      let copy = old.folder.appendingPathExtension("copy")
      try FileManager.default.copyItem(at: old.folder, to: copy)
      pair.meeting.isBlocked = true
      pair.meeting.drop()
      old.session.leave()
      let meeting = pair.meeting
      try #require(await eventually { !meeting.isWaiting(first) })
      let new = try Phone(
        first, at: pair.meeting, me: identity, folder: copy, resume: true, first: first,
        definitions: [pair.bench.definition(for: first)])
      if first == .host { pair.host = new } else { pair.guest = new }
      new.session.start()
      pair.meeting.isBlocked = false
      try await pair.untilRunning()
      #expect(pair.operating.reactor == reactor && reactor != nil)
    }
  }

  @Test("S11-07: 400 ms apart is accepted and 600 ms is not, on phones with different clocks")
  func keysTogether() async throws {
    for first in Player.pair {
      let pair = try await Pair(operator: first)
      pair.operating.start(.tutorial)
      try await pair.untilRunning()
      let index = 3
      /// The expert presses, and after `gap` seconds the operator does too.
      func press(_ gap: Double) async throws -> Bool {
        // Messages take longer while other tests run, and the time may only move on after them.
        let reads = pair.bench.reads
        pair.tick(1)  // Compares the clocks: this phone, the other one, and this one again.
        try #require(await eventually { pair.bench.reads >= reads + 3 })
        let before = pair.operating.reactor
        pair.expert.pressExpertKey()
        pair.bench.time += gap
        try #require(await eventually { pair.operating.reactor != before })
        solve(index, of: pair.operating)
        return pair.operating.reactor!.solved.contains(index)
      }
      #expect(try await !press(0.6))
      #expect(try await !press(0.6))

      // The expert's app starts again, and so does its clock.
      pair.bench.ahead[first.other]! -= 5_000
      pair.meeting.drop()
      try #require(await eventually { pair.meeting.connections == 2 })
      try await pair.untilRunning()
      #expect(try await !press(0.6))
      #expect(try await press(0.4))
      #expect(pair.operating.reactor?.strikes == 0)
    }
  }

  @Test("S11-08: a round that ends as the connection breaks ends for both players")
  func theResultIsNotLost() async throws {
    for first in Player.pair {
      let pair = try await Pair(seeds: [5, 6], operator: first)
      pair.operating.start(.one)
      try await pair.untilRunning()
      let (operating, expert) = (pair.operating, pair.expert)
      for index in 0..<2 { solve(index, of: operating) }
      pair.meeting.isBlocked = true
      pair.meeting.drop()
      solve(2, of: operating)
      #expect(operating.outcome == .teamWin && expert.outcome == nil)
      pair.meeting.isBlocked = false
      try #require(await eventually { expert.outcome == .teamWin })
    }
  }

  @Test("S11-08: a chosen level is on disk at once, on whichever phone chose it")
  func theStartIsSaved() async throws {
    for first in Player.pair {
      let pair = try await Pair(operator: first)
      pair.operating.start(.two)
      let phone = first == .host ? pair.host : pair.guest
      // Another phone reads the same files, as if this app had been killed just now.
      let copy = try Phone(
        first, at: Meeting(), me: phone.session.me, folder: phone.folder, resume: true,
        first: first, definitions: [pair.bench.definition(for: first)])
      let match = try #require(copy.session.match as? ReactorMatch)
      #expect(match.reactor != nil && match.reactor == pair.operating.reactor)
    }
  }

  @Test func damagedRoundsAreRefused() throws {
    let (messages, bench) = (Outbox(), Bench(seeds: [5, 6]))
    func match() -> ReactorMatch {
      ReactorMatch(
        id: UUID(), firstPlayer: .host, me: .host,
        channel: MatchChannel(
          send: { messages.sent.append(($0, $1)) }, save: {}, outcomeChanged: {}),
        tools: bench.tools(for: .host))
    }
    let original = match()
    original.start(.one)
    let state = String(decoding: try #require(original.hostState), as: UTF8.self)
    try match().resume(from: Data(state.utf8))
    for (good, bad) in [
      ("\"lastDigit\":6", "\"lastDigit\":12"), ("\"strikes\":0", "\"strikes\":-1"),
      ("\"solved\":[]", "\"solved\":[9]"), ("\"secondsLeft\":180", "\"secondsLeft\":1e9"),
    ] {
      let damaged = state.replacing(good, with: bad)
      #expect(damaged != state, "\(good) is not in \(state)")
      #expect(throws: PeerError.self) { try match().resume(from: Data(damaged.utf8)) }
    }
  }
}

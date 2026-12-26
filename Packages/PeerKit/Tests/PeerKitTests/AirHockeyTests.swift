import AirHockeyRules
import Foundation
import GameCore
import Testing

@testable import PeerKit

/// Two phones playing air hockey, on which the test moves time.
@MainActor
private struct Rink {
  let meeting = Meeting()
  let host: Phone
  let guest: Phone

  init(delay: @escaping @Sendable () -> Duration = { .zero }) async throws {
    meeting.delay = delay
    host = try Phone(.host, at: meeting, definitions: [.airHockey])
    guest = try Phone(.guest, at: meeting, definitions: [.airHockey])
    host.session.start()
    guest.session.start()
    try #require(await eventually { host.session.status == .connected })
    host.session.startMatch(of: .airHockey)
    try await untilReady()
  }

  var matches: [AirHockeyMatch] {
    [host, guest].compactMap { $0.session.match as? AirHockeyMatch }
  }
  var pucks: Int { matches.count { $0.table.puck != nil } }
  /// Pucks that left one phone and have not reached the other.
  var travelling: Int {
    matches[0].handoffsSent + matches[1].handoffsSent - received
  }
  var received: Int {
    matches.reduce(0) { $0 + $1.crossings - $1.handoffsSent }
  }

  func untilReady() async throws {
    try #require(
      await eventually {
        host.session.status == .connected && guest.session.status == .connected
          && matches.count == 2 && pucks == 1 && matches.allSatisfy { !$0.isRoundOver }
          && matches[0].roundNumber == matches[1].roundNumber
      })
  }

  /// Follows the puck and hits it towards the other phone.
  func play(_ match: AirHockeyMatch) {
    guard let puck = match.table.puck else {
      return match.advance(by: 1.0 / 120, paddleTo: Vector(0.5, 1.2))
    }
    let paddle = match.table.paddle
    let isBehind = paddle.y > puck.position.y + 0.1
    let target =
      isBehind
      ? puck.position
      : Vector(puck.position.x + (puck.position.x < 0.5 ? 0.2 : -0.2), HockeyTable.depth)
    match.advance(by: 1.0 / 120, paddleTo: target)
  }

  /// Puts the puck in front of a player's own goal, moving in.
  func shootIntoGoal(of player: Player) {
    for match in matches {
      match.table.puck =
        match.me == player
        ? .init(position: Vector(0.5, HockeyTable.depth - 0.06), velocity: Vector(0, 2)) : nil
    }
    let match = matches.first { $0.me == player }!
    match.advance(by: 0.05, paddleTo: Vector(0.9, 0.1))
  }
}

@MainActor @Suite struct AirHockeyTests {
  @Test("S9-03: with 0 to 200 ms delay there is exactly one puck through 200 crossings")
  func crossings() async throws {
    let rink = try await Rink { .milliseconds(Int.random(in: 0...200)) }
    var steps = 0
    var mostTravelling = 0
    var problem: String?
    let isDone = await eventually(within: .seconds(150)) {
      let matches = rink.matches
      for match in matches { rink.play(match) }
      steps += 1
      let total = rink.pucks + rink.travelling
      mostTravelling = max(mostTravelling, rink.travelling)
      // Between a goal and the next round there may be none, but never two.
      let mayBeNone =
        matches[0].isRoundOver || matches[1].isRoundOver || matches[0].score != matches[1].score
      if total > 1 || (total == 0 && !mayBeNone) { problem = "\(total) pucks at step \(steps)" }
      return problem != nil || rink.received >= 200 || matches[0].outcome != nil
    }
    #expect(problem == nil)
    #expect(isDone && rink.received >= 200)
    #expect(mostTravelling == 1)
  }

  @Test("S9-05: each goal counts once for the right player, and the seventh ends the match")
  func goals() async throws {
    let rink = try await Rink()
    func scores(_ host: Int, _ guest: Int) async throws {
      try #require(
        await eventually {
          rink.matches.allSatisfy { $0.score == [.host: host, .guest: guest] && !$0.isRoundOver }
        })
    }
    rink.shootIntoGoal(of: .guest)
    try await scores(1, 0)
    // The player who let it in starts with the puck.
    #expect(rink.matches[0].table.puck == nil)
    #expect(rink.matches[1].table.puck?.position == HockeyTable.centre)
    rink.shootIntoGoal(of: .host)
    try await scores(1, 1)
    #expect(rink.matches[0].table.puck?.position == HockeyTable.centre)

    // A repeated or old report changes nothing.
    let match = rink.matches[0]
    rink.shootIntoGoal(of: .guest)
    try await scores(2, 1)
    for number in 0..<match.roundNumber {
      try match.receive(.event, Data(#"{"goal":{"round":\#(number)}}"#.utf8))
      if match.score[.host]! > 2 { Issue.record("round \(number) counted again") }
    }

    for goals in 3...6 {
      rink.shootIntoGoal(of: .guest)
      try await scores(goals, 1)
      #expect(rink.matches.allSatisfy { $0.outcome == nil })
    }
    rink.shootIntoGoal(of: .guest)
    try await scores(7, 1)
    #expect(rink.matches.allSatisfy { $0.outcome == .win(.host) && $0.table.puck == nil })
    #expect(rink.host.session.tally(in: .airHockey).wins == 1)
    #expect(rink.guest.session.tally(in: .airHockey).losses == 1)
  }

  @Test("S9-06: a disconnect at any moment leaves one centred puck and the same score")
  func disconnects() async throws {
    let rink = try await Rink { .milliseconds(5) }
    rink.shootIntoGoal(of: .guest)
    try #require(await eventually { rink.matches[1].score[.host] == 1 })
    var generator = SplitMix64(seed: 96)
    var duringHandoff = 0
    for trial in 0..<60 {
      try await rink.untilReady()
      let score = rink.matches[0].score
      // Handoffs lost in earlier trials never arrive.
      let lost = rink.travelling
      // Half of the time, wait for the moment a puck is between the phones.
      let steps = generator.next(below: 120)
      var step = 0
      try #require(
        await eventually {
          for match in rink.matches { rink.play(match) }
          step += 1
          return trial.isMultiple(of: 2) ? rink.travelling == lost + 1 : step > steps
        })
      let scored = rink.matches[0].score != score || rink.matches.contains { $0.isRoundOver }
      if rink.travelling == lost + 1 { duringHandoff += 1 }
      let before = rink.matches[0].score
      rink.meeting.drop()
      try #require(await eventually { rink.host.session.status == .waiting })
      #expect(rink.pucks == 0 || rink.guest.session.status == .connected)
      try await rink.untilReady()

      let puck = try #require(rink.matches.compactMap(\.table.puck).first)
      #expect(puck == .init(position: HockeyTable.centre))
      #expect(rink.pucks == 1)
      if !scored { #expect(rink.matches.allSatisfy { $0.score == before }) }
      #expect(rink.matches[0].score == rink.matches[1].score)
      if rink.matches[0].outcome != nil { break }
    }
    #expect(duringHandoff >= 25)
  }

  @Test func theScoreSurvivesARelaunch() async throws {
    let rink = try await Rink()
    rink.shootIntoGoal(of: .guest)
    try #require(await eventually { rink.matches[1].score[.host] == 1 })
    let saved = SavedMatch(
      id: rink.matches[0].id, game: .airHockey, firstPlayer: .host,
      hostState: rink.matches[0].hostState)
    let match = try AirHockeyMatch(
      saved: saved, state: try #require(saved.hostState),
      channel: MatchChannel(send: { _, _ in }, save: {}, outcomeChanged: {}))
    #expect(match.score == [.host: 1, .guest: 0] && match.table.puck == nil)
    match.connected()
    #expect(match.score == [.host: 1, .guest: 0])
  }
}

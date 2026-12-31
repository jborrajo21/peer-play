import Foundation
import GameCore
import PingPongRules
import Testing

@testable import PeerKit

/// Two phones playing ping pong, on which the test moves time.
@MainActor
private struct Hall {
  let meeting = Meeting()
  let host: Phone
  let guest: Phone

  init(first: Player = .host, delay: @escaping @Sendable () -> Duration = { .zero }) async throws {
    meeting.delay = delay
    host = try Phone(.host, at: meeting, first: first, definitions: [.pingPong])
    guest = try Phone(.guest, at: meeting, first: first, definitions: [.pingPong])
    host.session.start()
    guest.session.start()
    try #require(await eventually { host.session.status == .connected })
    host.session.startMatch(of: .pingPong)
    try await untilReady()
  }

  var matches: [PingPongMatch] {
    [host, guest].compactMap { $0.session.match as? PingPongMatch }
  }
  /// How many phones decide what happens to the ball.
  var balls: Int { matches.count { $0.table.ball != nil } }
  var received: Int { matches.reduce(0) { $0 + $1.hitsReceived } }
  /// Hits that left one phone and have not reached the other.
  var travelling: Int { matches.reduce(0) { $0 + $1.hitsSent } - received }
  var points: Int { matches[0].score.of(.host) + matches[0].score.of(.guest) }

  func untilReady() async throws {
    try #require(
      await eventually {
        host.session.status == .connected && guest.session.status == .connected
          && matches.count == 2 && balls == 1 && matches.allSatisfy { !$0.isPointOver }
          && matches[0].roundNumber == matches[1].roundNumber
      })
  }

  /// Everybody returns every ball, except the player who has to lose this point.
  func play(loser: Player? = nil) {
    for match in matches {
      let isServing = match.isServing
      let target =
        match.me == loser && !isServing ? Vector(0, PingPongTable.depth) : match.table.goodTarget
      match.advance(by: 1.0 / 120, batTo: target)
    }
  }

  func playPoint(losing loser: Player) async throws {
    let before = points
    try #require(
      await eventually {
        play(loser: loser)
        return points == before + 1
      })
    try #require(
      await eventually { matches[0].score == matches[1].score && !matches[1].isPointOver })
  }
}

@MainActor @Suite struct PingPongTests {
  @Test("S13-03: with 0 to 200 ms delay, one phone decides at every step through 200 hits")
  func hits() async throws {
    let hall = try await Hall { .milliseconds(Int.random(in: 0...200)) }
    var (steps, points) = (0, 0)
    var problem: String?
    var last = hall.matches[0].score
    let isDone = await eventually(within: .seconds(150)) {
      let matches = hall.matches
      // A point is lost from time to time.
      let loser: Player? = hall.received % 25 > 20 ? (hall.points % 2 == 0 ? .host : .guest) : nil
      hall.play(loser: loser)
      steps += 1
      let total = hall.balls + hall.travelling
      let mayBeNone =
        matches[0].isPointOver || matches[1].isPointOver
        || matches[0].roundNumber != matches[1].roundNumber
      if total > 1 || (total == 0 && !mayBeNone) { problem = "\(total) balls at step \(steps)" }
      if matches[0].score != last {
        let new = matches[0].score
        let gained = Player.allCases.map { new.of($0) - last.of($0) }
        if gained.sorted() != [0, 1] { problem = "\(gained) points at once" }
        points += 1
        last = new
      }
      return problem != nil || hall.received >= 200 || matches[0].outcome != nil
    }
    #expect(problem == nil)
    #expect(isDone && hall.received >= 200)
    #expect(points >= 3 && points == hall.points)
  }

  @Test("S13-03: a match is won at 11, and counts once for each player")
  func aWholeMatch() async throws {
    let hall = try await Hall(first: .guest)
    for point in 1...10 {
      let server: Player = (point - 1) / 2 % 2 == 0 ? .guest : .host
      #expect(hall.matches.allSatisfy { $0.isServing == ($0.me == server) })
      #expect(hall.matches.allSatisfy { $0.isOpponentServing == ($0.me != server) })
      try await hall.playPoint(losing: .guest)
      #expect(hall.matches.allSatisfy { $0.score.of(.host) == point && $0.outcome == nil })
      try await hall.untilReady()

      // A repeated or old report changes nothing.
      let match = hall.matches[0]
      let ball = match.table.ball
      match.table.ball = nil
      try match.receive(.event, Data(#"{"missed":{"round":\#(match.roundNumber - 1)}}"#.utf8))
      #expect(match.score.of(.host) == point)
      match.table.ball = ball
    }
    try await hall.playPoint(losing: .guest)
    #expect(hall.matches.allSatisfy { $0.outcome == .win(.host) && $0.visibleBall == nil })
    #expect(hall.host.session.tally(in: .pingPong).wins == 1)
    #expect(hall.guest.session.tally(in: .pingPong).losses == 1)
  }

  @Test("S13-04: a disconnect at any moment replays the point with the same score and server")
  func disconnects() async throws {
    let hall = try await Hall { .milliseconds(5) }
    try await hall.playPoint(losing: .guest)
    var generator = SplitMix64(seed: 134)
    var (duringHit, duringPoint) = (0, 0)
    for trial in 0..<60 {
      try await hall.untilReady()
      let score = hall.matches[0].score
      let lost = hall.travelling
      let steps = generator.next(below: 400)
      var step = 0
      try #require(
        await eventually {
          hall.play(loser: trial.isMultiple(of: 7) ? .host : nil)
          step += 1
          return trial.isMultiple(of: 2) ? hall.travelling == lost + 1 : step > steps
        })
      let scored = hall.matches[0].score != score || hall.matches.contains { $0.isPointOver }
      if hall.travelling == lost + 1 { duringHit += 1 }
      if !scored { duringPoint += 1 }
      let before = hall.matches[0].score
      hall.meeting.isBlocked = true
      hall.meeting.drop()
      try #require(await eventually { hall.host.session.status == .waiting })
      try #require(await eventually { hall.guest.session.status == .waiting })
      // Nobody can play on alone.
      hall.play()
      #expect(hall.matches.allSatisfy { $0.visibleBall == nil && !$0.isServing })
      hall.meeting.isBlocked = false
      try await hall.untilReady()

      let (first, second) = (hall.matches[0], hall.matches[1])
      #expect(first.score == second.score && first.score == before)
      if !scored { #expect(first.score.server == score.server) }
      #expect(hall.matches.allSatisfy { $0.isServing == ($0.me == $0.score.server) })
      let server = first.isServing ? first : second
      #expect(server.table.ball == .resting(isReady: false) && server.table.hits == 0)
      if first.outcome != nil { break }
    }
    #expect(duringHit >= 25 && duringPoint >= 40)
  }

  @Test("S13-04: a point is on disk at once, and survives a relaunch")
  func pointsAreSaved() async throws {
    let hall = try await Hall()
    for points in 1...2 {
      try await hall.playPoint(losing: .guest)
      // Another phone reads the same files, as if this app had been killed just now.
      let phone = try Phone(
        .host, at: Meeting(), me: hall.host.session.me, folder: hall.host.folder, resume: true,
        definitions: [.pingPong])
      let match = try #require(phone.session.match as? PingPongMatch)
      #expect(match.score == hall.matches[0].score && match.score.of(.host) == points)
      #expect(match.visibleBall == nil)
    }
  }

  @Test("S13-05: each phone shows the bat and the ball where they are on the other phone")
  func wholeTable() async throws {
    let hall = try await Hall { .milliseconds(3) }
    var (shown, compared) = (0, 0)
    var problem: String?
    let clock = ContinuousClock()
    var lastStep = clock.now
    try #require(
      await eventually(within: .seconds(60)) {
        // Messages take real time, also when other tests keep this Mac busy. Without a pause,
        // the game would run far ahead of them.
        guard clock.now - lastStep >= .milliseconds(5) else { return false }
        hall.play()
        lastStep = clock.now
        for (match, other) in zip(hall.matches, hall.matches.reversed()) {
          guard match.roundNumber == other.roundNumber, !match.isPointOver, !other.isPointOver
          else { continue }
          guard let seen = match.visibleBall?.position else {
            problem = "shows no ball"
            continue
          }
          if let own = match.table.ballPosition, own != seen { problem = "shows another ball" }
          if match.table.ball == nil, let ball = other.table.ballPosition {
            compared += 1
            // A few milliseconds at full speed.
            if PingPongTable.distance(seen, Flight.turned(ball)) < 0.15 { shown += 1 }
          }
        }
        return problem != nil || compared > 2_000 && hall.received > 20
      })
    #expect(problem == nil)
    #expect(Double(shown) > 0.9 * Double(compared), "\(shown) of \(compared)")

    // Standing still, both see exactly the same.
    let target = Vector(0.3, 0.5)
    try #require(
      await eventually {
        for match in hall.matches where match.table.ball == nil || match.isServing {
          match.advance(by: 1.0 / 60, batTo: target)
        }
        return hall.matches.contains {
          PingPongTable.distance($0.opponentBat, Flight.turned(target)) < 1e-3
        }
      })
  }

  @Test("S13-05: a ball on its way never flies backwards, and stays close, at 80 ms delay")
  func theBallNeverJumpsBack() async throws {
    let hall = try await Hall { .milliseconds(80) }
    var last: [Player: (flight: Int, y: Double)] = [:]
    var steps = 0
    var problem: String?
    let start = ContinuousClock.now
    var before = start
    try #require(
      await eventually(within: .seconds(60)) {
        // Real time, so that the delay is as long as it is for players.
        let now = ContinuousClock.now
        let elapsed = min(before.duration(to: now) / .seconds(1), 0.1)
        before = now
        for match in hall.matches {
          match.advance(by: elapsed, batTo: match.table.goodTarget)
          guard match.table.ball == nil, !match.isOpponentServing,
            let y = match.visibleBall?.position.y
          else { continue }
          if let old = last[match.me], old.flight == match.hitsSent, y > old.y + 1e-9 {
            problem = "back by \(y - old.y)"
          }
          last[match.me] = (match.hitsSent, y)
          steps += 1
        }
        return problem != nil || hall.received >= 6
      })
    #expect(problem == nil && steps > 50)
    // Both count the same hits, and so agree how fast the next one is.
    #expect(hall.matches.map(\.table.hits).max() == hall.matches.map(\.hitsSent).reduce(0, +))
  }

  @Test("S13-05: the shown ball moves between messages, and follows them")
  func theBallFollowsMessages() throws {
    let match = PingPongMatch(
      id: UUID(), firstPlayer: .host, me: .host,
      channel: MatchChannel(send: { _, _ in }, save: {}, outcomeChanged: {}))
    match.connected()
    for _ in 0..<200 where match.hitsSent == 0 {
      match.advance(by: 0.02, batTo: match.table.goodTarget)
    }
    let start = try #require(match.visibleBall?.position.y)
    match.advance(by: 0.1, batTo: .zero)
    let moved = try #require(match.visibleBall?.position.y)
    #expect(moved < start - 0.05)
    func hear(_ time: Double) throws {
      try match.receive(
        .event,
        Data(#"{"motion":{"_0":{"round":1,"bat":[0.5,0.7],"ballTime":\#(time)}}}"#.utf8))
    }
    // Far behind: it goes on more slowly. Far ahead: it catches up.
    try hear(0.01)
    match.advance(by: 0.1, batTo: .zero)
    let slow = try #require(match.visibleBall?.position.y)
    #expect(slow < moved && moved - slow < 0.6 * (start - moved))
    try hear(0.6)
    match.advance(by: 0.1, batTo: .zero)
    let fast = try #require(match.visibleBall?.position.y)
    #expect(slow - fast > 1.5 * (start - moved))
  }

  @Test("S13-05: what the other phone shows never moves the ball or the score here")
  func motionIsOnlyShown() throws {
    let match = PingPongMatch(
      id: UUID(), firstPlayer: .host, me: .host,
      channel: MatchChannel(send: { _, _ in }, save: {}, outcomeChanged: {}))
    match.connected()
    let before = match.table
    func receive(_ round: Int, _ x: String, _ time: String = "0.4") throws {
      try match.receive(
        .event,
        Data(
          #"{"motion":{"_0":{"round":\#(round),"bat":[\#(x),0.4],"ballTime":\#(time)}}}"#.utf8))
    }
    try receive(1, "0.25")
    #expect(match.opponentBat == Vector(0.75, -0.4))
    #expect(match.table == before && match.visibleBall?.position == before.ballPosition)
    // Old ones are ignored, and impossible places are not shown.
    try receive(0, "0.9")
    #expect(match.opponentBat == Vector(0.75, -0.4))
    try receive(1, "1e30", "-1e30")
    #expect(match.opponentBat == Vector(0, -0.4) && match.table == before)
    #expect(throws: (any Error).self) { try receive(1, "1e999") }
    #expect(match.score == PingPongScore(firstServer: .host))
  }

  @Test("S13-03: copies, old, missing and impossible hits never make a second ball")
  func repeatedMessages() throws {
    let match = PingPongMatch(
      id: UUID(), firstPlayer: .guest, me: .host,
      channel: MatchChannel(send: { _, _ in }, save: {}, outcomeChanged: {}))
    match.connected()
    #expect(match.table.ball == nil && match.roundNumber == 1 && !match.isServing)
    func receive(_ id: Int, landing: Double = -0.4, speed: Double = 1.2) throws {
      try match.receive(
        .event,
        Data(
          #"{"hit":{"_0":{"id":\#(id),"hits":1,"flight":{"start":[0.5,0.52],"landing":[0.5,\#(landing)],"speed":\#(speed)}}}}"#
            .utf8))
    }
    for (landing, speed) in [(0.4, 1.2), (-0.8, 1.2), (-0.4, 0), (-0.4, -1), (-0.4, 50)] {
      #expect(throws: PeerError.self) {
        try receive(1_000_001, landing: landing, speed: speed)
      }
    }
    try receive(1_000_001)
    #expect(match.table.ball != nil && match.hitsReceived == 1)
    // While this phone has the ball, the other one cannot miss it.
    try match.receive(.event, Data(#"{"missed":{"round":1}}"#.utf8))
    #expect(match.score.of(.host) == 0)

    match.table.ball = nil
    for old in [1_000_001, 1_000_000, 1, 0, -5] {
      try receive(old)
      #expect(match.table.ball == nil && match.hitsReceived == 1)
    }
    #expect(throws: HandoffError.self) { try receive(1_000_003) }
    try receive(1_000_002)
    #expect(match.table.ball != nil && match.hitsReceived == 2)
  }

  @Test func damagedRoundsAreRefused() throws {
    func restore(_ number: Int, _ host: Int, _ guest: Int, first: String = "host") throws {
      let state =
        #"{"number":\#(number),"score":{"firstServer":"\#(first)","points":["host",\#(host),"guest",\#(guest)]}}"#
      _ = try PingPongMatch(
        saved: SavedMatch(id: UUID(), game: .pingPong, firstPlayer: .host, hostState: nil),
        state: Data(state.utf8),
        channel: MatchChannel(send: { _, _ in }, save: {}, outcomeChanged: {}))
    }
    try restore(12, 6, 5)
    try restore(40, 14, 12)
    for (number, host, guest) in [
      (Int.max, 0, 0), (-1, 0, 0), (3, 12, 0), (3, -1, 0), (3, 15, 12), (3, Int.max, Int.max),
    ] {
      #expect(throws: PeerError.self) { try restore(number, host, guest) }
    }
    #expect(throws: PeerError.self) { try restore(3, 1, 1, first: "guest") }
  }
}

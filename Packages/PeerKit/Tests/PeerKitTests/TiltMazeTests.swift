import Foundation
import GameCore
import Testing
import TiltMazeRules

@testable import PeerKit

@MainActor
private struct Table {
  let meeting = Meeting()
  let host: Phone
  let guest: Phone

  init(first: Player, delay: Duration = .zero) async throws {
    meeting.delay = { delay }
    host = try Phone(.host, at: meeting, first: first, definitions: [.tiltMaze])
    guest = try Phone(.guest, at: meeting, first: first, definitions: [.tiltMaze])
    host.session.start()
    guest.session.start()
    try #require(await eventually { host.session.status == .connected })
    host.session.startMatch(of: .tiltMaze)
    try await untilReady()
  }

  var matches: [TiltMazeMatch] {
    [host, guest].compactMap { $0.session.match as? TiltMazeMatch }
  }
  var marbles: Int { matches.count { $0.board?.marble != nil } }
  var isOver: Bool { matches.allSatisfy { $0.outcome != nil } }

  func untilReady() async throws {
    try #require(
      await eventually {
        host.session.status == .connected && guest.session.status == .connected
          && matches.count == 2 && marbles == 1
          && matches[0].round == meeting.connections && matches[1].round == matches[0].round
      })
  }

  func play() {
    for match in matches {
      guard let board = match.board, let level = match.level else { continue }
      match.advance(
        by: 1.0 / 60,
        acceleration: MazeGuide.acceleration(on: board, in: level, player: match.me))
    }
  }
}

@MainActor @Suite struct TiltMazeTests {
  @Test(arguments: Player.allCases) func theMazeIsWonTogether(first: Player) async throws {
    let table = try await Table(first: first, delay: .milliseconds(2))
    #expect(table.matches[0].level == table.matches[1].level)
    var most = 0
    #expect(
      await eventually(within: .seconds(60)) {
        table.play()
        most = max(most, table.marbles)
        return table.isOver
      })
    #expect(most == 1)
    #expect(table.matches.allSatisfy { $0.outcome == .teamWin && $0.keys == [.host, .guest] })
    #expect(table.matches[0].crossings >= 3)
  }

  @Test("S10-05: a disconnect returns the marble to its last crossing and keeps the keys")
  func disconnects() async throws {
    for first in Player.allCases {
      let table = try await Table(first: first, delay: .milliseconds(2))
      // Before any crossing, the marble returns to the start.
      let start = table.matches[0].level!.start
      for _ in 0..<20 { table.play() }
      try await drop(table)
      let owner = table.matches.first { $0.me == first }!
      #expect(owner.board?.marble == .init(position: MarbleBoard.centre(of: start)))

      var (seenKeys, tested) = (Set<Player>(), 0)
      while !table.isOver {
        let crossings = table.matches.map(\.crossings)
        let isWaiting = await eventually(within: .seconds(60)) {
          table.play()
          return table.isOver
            || (table.matches.map(\.crossings) != crossings && table.marbles == 1)
        }
        try #require(isWaiting)
        if table.isOver { break }
        // Now the marble is on a phone, somewhere after its last crossing.
        let owner = table.matches.first { $0.board?.marble != nil }!
        let column = Int(owner.board!.marble!.position.x * 6)
        for _ in 0..<30 where owner.hasMarble { table.play() }
        guard owner.hasMarble else { continue }
        let keys = table.matches.reduce(Set()) { $0.union($1.keys) }
        try await drop(table)
        #expect(owner.board?.marble?.position == MarbleBoard.centre(of: .init(column, 0)))
        #expect(owner.board?.marble?.velocity == .zero)
        try #require(await eventually { table.matches.allSatisfy { $0.keys == keys } })
        for match in table.matches {
          #expect(match.board?.isGateOpen == keys.contains(match.me.other))
          #expect(match.board?.hasKey == !keys.contains(match.me))
        }
        seenKeys.formUnion(keys)
        tested += 1
      }
      #expect(tested >= 3 && seenKeys == [.host, .guest])
    }
  }

  private func drop(_ table: Table) async throws {
    let connections = table.meeting.connections
    table.meeting.drop()
    try #require(await eventually { table.meeting.connections == connections + 1 })
    try await table.untilReady()
  }

  @Test func progressSurvivesARelaunch() async throws {
    let table = try await Table(first: .host)
    let host = table.matches[0]
    try #require(
      await eventually(within: .seconds(60)) {
        table.play()
        return host.keys == [.host, .guest] && host.hasMarble
      })
    let saved = SavedMatch(
      id: host.id, game: .tiltMaze, firstPlayer: .host, hostState: host.hostState)
    let channel = MatchChannel(send: { _, _ in }, save: {}, outcomeChanged: {})
    let match = try TiltMazeMatch(
      saved: saved, state: try #require(saved.hostState), channel: channel)
    #expect(match.level == host.level && match.keys == host.keys && !match.hasMarble)
    match.connected()
    #expect(match.hasMarble && match.board?.isGateOpen == true)

    let old = String(decoding: saved.hostState!, as: UTF8.self)
      .replacing("\"generatorVersion\":1", with: "\"generatorVersion\":2")
    #expect(throws: PeerError.malformedMessage) {
      try TiltMazeMatch(saved: saved, state: Data(old.utf8), channel: channel)
    }
  }
}

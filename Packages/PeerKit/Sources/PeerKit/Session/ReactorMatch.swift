import Foundation
import GameCore
import Observation
import ReactorRules

/// One round of Reactor. The first player is the operator, so the roles swap with each rematch.
///
/// The reactor lives on the operator's phone, whichever of the two hosts the session. The
/// expert's phone gets the level and the manual's seed, and in the end the result. It is never
/// told anything about the modules, not even that one was solved.
@MainActor @Observable
public final class ReactorMatch: AnyMatch {
  private struct Saved: Codable {
    var reactor: Reactor?
    var outcome: Outcome?
  }

  enum Message: Codable {
    // From the operator
    case manual(seed: UInt64, level: ReactorLevel, generatorVersion: Int)
    case clock(sent: Double)
    case result(isWon: Bool)
    // From the expert
    case ready
    /// The expert's app would show another manual for the same seed.
    case refused
    case clockAnswer(sent: Double, answered: Double)
    case key(pressed: Double)
  }

  public let id: UUID
  public let game = Game.reactor
  public let firstPlayer: Player
  public let me: Player
  public private(set) var outcome: Outcome?
  /// Nil on the expert's phone, before the level is chosen, and while disconnected.
  public private(set) var operatorView: OperatorView?
  /// Nil on the operator's phone.
  public private(set) var manual: ReactorManual?
  /// The two apps have different manuals, so the round cannot start.
  public private(set) var isRefused = false
  /// Both phones are ready, and time is running.
  public private(set) var isRunning = false

  @ObservationIgnored private(set) var reactor: Reactor?
  @ObservationIgnored private var comparison = ClockComparison()
  @ObservationIgnored private var sinceComparison = Duration.seconds(1)
  @ObservationIgnored private let channel: MatchChannel
  @ObservationIgnored private let tools: Tools

  /// Replaced in tests.
  public struct Tools {
    public var randomSeed: () -> UInt64
    /// Seconds on a clock that never jumps, and goes on while the phone sleeps.
    public var now: () -> Double
    var generatorVersion = ReactorManual.generatorVersion

    public init(
      randomSeed: @escaping () -> UInt64 = { .random(in: .min ... .max) },
      now: @escaping () -> Double = { ReactorMatch.secondsSinceLaunch }
    ) {
      (self.randomSeed, self.now) = (randomSeed, now)
    }
  }

  private nonisolated static let launch = ContinuousClock.now
  public nonisolated static var secondsSinceLaunch: Double {
    let time = launch.duration(to: .now)
    return Double(time.components.seconds) + time.fraction
  }

  init(id: UUID, firstPlayer: Player, me: Player, channel: MatchChannel, tools: Tools) {
    (self.id, self.firstPlayer, self.me) = (id, firstPlayer, me)
    (self.channel, self.tools) = (channel, tools)
  }

  public var isOperator: Bool { me == firstPlayer }

  public var hostState: Data? {
    try? JSONEncoder().encode(Saved(reactor: reactor, outcome: outcome))
  }

  /// Continues from what this phone had saved.
  public func resume(from state: Data) throws {
    let saved = try JSONDecoder().decode(Saved.self, from: state)
    guard saved.reactor?.isPossible != false else { throw PeerError.malformedMessage }
    (reactor, outcome) = (isOperator ? saved.reactor : nil, saved.outcome)
  }

  public func connected() {
    // The other app may have started again, and its clock with it.
    comparison = ClockComparison()
    reactor?.forgetPresses()
    sinceComparison = .seconds(1)
    guard isOperator, let reactor else { return }
    send(
      .manual(
        seed: reactor.manualSeed, level: reactor.level,
        generatorVersion: tools.generatorVersion))
    if outcome != nil { send(.result(isWon: reactor.isWon)) }
  }

  public func disconnected() {
    isRunning = false
    operatorView = nil
    channel.save()
  }

  public func tick(_ elapsed: Duration) {
    guard isOperator, isRunning, outcome == nil else { return }
    sinceComparison += elapsed
    if sinceComparison >= .seconds(1) {
      sinceComparison = .zero
      send(.clock(sent: tools.now()))
    }
    change { $0.advance(by: Double(elapsed.components.seconds) + elapsed.fraction) }
  }

  // MARK: The operator's actions

  public func start(_ level: ReactorLevel) {
    guard isOperator, reactor == nil else { return }
    // Two unrelated seeds. If one could be worked out from the other, the expert's phone
    // would know the modules.
    reactor = Reactor(
      level: level, manualSeed: tools.randomSeed(), moduleSeed: tools.randomSeed())
    channel.save()
    connected()
  }

  public func submit(_ answer: ReactorAnswer, to index: Int) {
    change { $0.submit(answer, to: index) }
  }

  public func hold(_ angle: Double, at index: Int, for seconds: Double) {
    change { $0.hold(angle, at: index, for: seconds) }
  }

  public func release(_ index: Int) {
    change { $0.release(index) }
  }

  public func pressKey(_ key: ReactorKey, at index: Int) {
    change { $0.pressKey(key, at: index, time: tools.now()) }
  }

  // MARK: The expert's action

  public func pressExpertKey() {
    guard !isOperator, isRunning, outcome == nil else { return }
    send(.key(pressed: tools.now()))
  }

  // MARK: Messages

  public func receive(_ kind: Envelope.Kind, _ payload: Data) throws {
    guard kind == .event else { throw PeerError.malformedMessage }
    switch (try JSONDecoder().decode(Message.self, from: payload), isOperator) {
    case (.manual(let seed, let level, let version), false):
      guard version == tools.generatorVersion else {
        isRefused = true
        return send(.refused)
      }
      isRefused = false
      if manual == nil { manual = ReactorManual(seed: seed, level: level) }
      isRunning = outcome == nil
      send(.ready)
    case (.clock(let sent), false):
      send(.clockAnswer(sent: sent, answered: tools.now()))
    case (.result(let isWon), false): finish(isWon: isWon)
    case (.ready, true):
      isRefused = false
      guard outcome == nil, let reactor else { return }
      isRunning = true
      operatorView = reactor.operatorView
    case (.refused, true): isRefused = true
    case (.clockAnswer(let sent, let answered), true):
      comparison.add(sent: sent, answered: answered, received: tools.now())
    case (.key(let pressed), true):
      guard let time = comparison.local(pressed) else { return }
      change { $0.expertPressedKey(time: time) }
    default: throw PeerError.malformedMessage
    }
  }

  private func change(_ action: (inout Reactor) -> Void) {
    guard isRunning, outcome == nil, var next = reactor else { return }
    let before = next
    action(&next)
    guard next != before else { return }
    reactor = next
    operatorView = next.operatorView
    if next.isOver {
      finish(isWon: next.isWon)
      send(.result(isWon: next.isWon))
    } else if next.solved != before.solved || next.strikes != before.strikes {
      channel.save()
    }
  }

  private func finish(isWon: Bool) {
    guard outcome == nil else { return }
    isRunning = false
    outcome = isWon ? .teamWin : .teamLoss
    channel.save()
    channel.outcomeChanged()
  }

  private func send(_ message: Message) {
    guard let data = try? JSONEncoder().encode(message) else { return }
    channel.send(.event, data)
  }
}

extension Duration {
  fileprivate var fraction: Double { Double(components.attoseconds) / 1e18 }
}

extension GameDefinition {
  public static func reactor(_ tools: ReactorMatch.Tools = .init()) -> GameDefinition {
    GameDefinition(
      game: .reactor,
      start: { id, first, _, channel in
        ReactorMatch(id: id, firstPlayer: first, me: .host, channel: channel, tools: tools)
      },
      restore: { saved, state, channel in
        let match = ReactorMatch(
          id: saved.id, firstPlayer: saved.firstPlayer, me: .host, channel: channel, tools: tools)
        try match.resume(from: state)
        return match
      },
      join: { id, first, channel in
        ReactorMatch(id: id, firstPlayer: first, me: .guest, channel: channel, tools: tools)
      })
  }
}

import Foundation

public enum PeerLinkEvent: Equatable, Sendable {
  /// The other phone said hello with a matching version.
  case ready(Envelope)
  case message(Envelope)
  /// Always the last event. The error is nil when the connection ended normally.
  case closed(PeerError?)
}

/// Exchanges messages with the other phone over a byte transport.
public actor PeerLink {
  public nonisolated let events: AsyncStream<PeerLinkEvent>
  private let continuation: AsyncStream<PeerLinkEvent>.Continuation
  private let transport: any ByteTransport
  private let sessionID: UUID
  private let version: Int
  private var decoder: FrameDecoder
  private var nextSequence = 0
  private var lastReceived = -1
  private var isReady = false
  private var isClosed = false
  private var reader: Task<Void, Never>?
  private var deadline: Task<Void, any Error>?
  private var pongs: AsyncStream<Int>.Continuation?
  private let heartbeat: Duration
  private var lastHeard = ContinuousClock.now
  private var heart: Task<Void, Never>?

  /// Pings every `heartbeat` and gives up after three without hearing anything. TCP alone
  /// can look alive for a long time after the other app was suspended.
  public init(
    transport: any ByteTransport, sessionID: UUID, version: Int = Envelope.currentVersion,
    heartbeat: Duration = .seconds(2)
  ) {
    self.heartbeat = heartbeat
    self.transport = transport
    self.sessionID = sessionID
    self.version = version
    decoder = FrameDecoder(version: version)
    (events, continuation) = AsyncStream.makeStream()
  }

  /// Says hello and starts reading. `hello` is passed to the other phone's `ready` event.
  /// The other phone must answer within `timeout`.
  public func start(hello: Data = Data(), timeout: Duration = .seconds(10)) throws {
    guard reader == nil else { return }
    try send(.hello, payload: hello)
    let events = transport.events
    reader = Task {
      for await event in events { handle(event) }
    }
    deadline = Task {
      try await Task.sleep(for: timeout)
      if !isReady { finish(with: .timedOut) }
    }
  }

  public func send(_ kind: Envelope.Kind, payload: Data = Data()) throws {
    guard !isClosed else { throw PeerError.disconnected }
    let envelope = Envelope(
      protocolVersion: version, sessionID: sessionID, sequence: nextSequence, kind: kind,
      payload: payload)
    transport.send(try Framing.encode(envelope))
    nextSequence += 1
  }

  /// Says goodbye, so that the other phone knows this was on purpose.
  public func close() {
    guard !isClosed else { return }
    try? send(.bye)
    finish(with: nil)
  }

  /// Breaks the connection without a goodbye, so that both phones try again.
  public func drop() {
    finish(with: .disconnected)
  }

  private func startHeart() {
    heart = Task { [weak self, heartbeat] in
      while !Task.isCancelled {
        try? await Task.sleep(for: heartbeat)
        guard !Task.isCancelled, let self else { return }
        await beat()
      }
    }
  }

  private func beat() {
    if ContinuousClock.now - lastHeard > heartbeat * 3 {
      finish(with: .disconnected)
    } else {
      try? send(.ping)
    }
  }

  private func handle(_ event: TransportEvent) {
    guard !isClosed else { return }
    switch event {
    case .received(let data):
      lastHeard = .now
      decoder.append(data)
      do {
        while !isClosed, let envelope = try decoder.next() { try handle(envelope) }
      } catch {
        finish(with: error as? PeerError ?? .malformedMessage)
      }
    case .closed(let error):
      // Without a goodbye, the other phone did not mean to leave.
      finish(with: error ?? .disconnected)
    }
  }

  private func handle(_ envelope: Envelope) throws {
    guard envelope.sequence > lastReceived else { return }
    lastReceived = envelope.sequence
    guard isReady else {
      guard envelope.kind == .hello else { throw PeerError.malformedMessage }
      isReady = true
      startHeart()
      deadline?.cancel()
      continuation.yield(.ready(envelope))
      return
    }
    switch envelope.kind {
    case .hello: throw PeerError.malformedMessage
    case .ping: try send(.pong, payload: envelope.payload)
    case .pong: Int(String(decoding: envelope.payload, as: UTF8.self)).map { _ = pongs?.yield($0) }
    case .bye: finish(with: nil)
    case .roster, .start, .move, .snapshot, .event: continuation.yield(.message(envelope))
    }
  }

  private func finish(with error: PeerError?) {
    guard !isClosed else { return }
    isClosed = true
    heart?.cancel()
    deadline?.cancel()
    transport.close()
    pongs?.finish()
    continuation.yield(.closed(error))
    continuation.finish()
  }
}

public struct PingReport: Equatable, Sendable {
  public let count: Int
  public let arrivedInOrder: Bool
  public let median: Duration
  public let worst: Duration
}

extension PeerLink {
  /// Sends pings at a steady pace and times the replies.
  public func measurePings(
    count: Int = 1_000, interval: Duration = .milliseconds(10)
  ) async throws -> PingReport {
    let clock = ContinuousClock()
    let (replies, continuation) = AsyncStream<Int>.makeStream()
    pongs = continuation
    defer {
      continuation.finish()
      pongs = nil
    }

    var sent: [ContinuousClock.Instant] = []
    let collector = Task {
      var arrivals: [(index: Int, time: ContinuousClock.Instant)] = []
      for await index in replies {
        arrivals.append((index, clock.now))
        if arrivals.count == count { break }
      }
      return arrivals
    }
    for index in 0..<count {
      sent.append(clock.now)
      try send(.ping, payload: Data(String(index).utf8))
      try await Task.sleep(for: interval)
    }
    let timer = Task {
      try await Task.sleep(for: .seconds(10))
      continuation.finish()
    }
    let arrivals = await collector.value
    timer.cancel()
    guard arrivals.count == count, count > 0 else { throw PeerError.disconnected }

    let inOrder = arrivals.map(\.index) == Array(0..<count)
    let times = arrivals.compactMap { arrival in
      sent.indices.contains(arrival.index) ? arrival.time - sent[arrival.index] : nil
    }.sorted()
    guard let worst = times.last else { throw PeerError.malformedMessage }
    return PingReport(
      count: count, arrivedInOrder: inOrder, median: times[times.count / 2], worst: worst)
  }
}

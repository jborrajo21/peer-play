import CryptoKit
import Foundation
import GameCore
import Network
import os

/// Where the relay for playing online is.
public struct RelayAddress: Equatable, Sendable {
  let url: URL

  /// The host's name. Always encrypted, except on this device, for tests.
  public init?(_ text: String) {
    let isLocal = text.hasPrefix("ws://127.0.0.1:")
    let name = isLocal ? String(text.dropFirst(5)) : text
    guard name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || ".-:".contains($0)) }),
      name.contains("."), let url = URL(string: (isLocal ? "ws://" : "wss://") + name + "/"),
      url.host != nil
    else { return nil }
    self.url = url
  }
}

/// Meets the other phone in a room on the relay.
public enum RelayConnector {
  static func name(room: String, role: Player) -> String { "peerplay.\(room).\(role.rawValue)" }

  /// Waits for the other phone for as long as it takes. Fails if the relay cannot be reached.
  public static func connect(
    to relay: RelayAddress, code: OnlineCode, role: Player, timeout: Duration = .seconds(15)
  ) async throws -> any ByteTransport {
    let secrets = await Task.detached(priority: .userInitiated) { code.secrets() }.value
    try Task.checkCancellation()
    let socket = RelaySocket(to: relay, name: name(room: secrets.room, role: role))
    return try await withTaskCancellationHandler {
      do {
        try await socket.open(within: timeout)
        guard case .text("ready") = try await socket.receive() else {
          throw PeerError.malformedMessage
        }
        let mine = SealedChannel.greeting()
        socket.send(mine)
        // The other phone is there, so it answers at once, or it has gone without a word.
        let theirs = try await socket.closing(after: timeout) { try await socket.receive() }
        guard case .data(let theirs) = theirs, theirs.count == SealedChannel.greetingSize else {
          throw PeerError.malformedMessage
        }
        let channel = SealedChannel(key: secrets.key, me: role, mine: mine, theirs: theirs)
        return RelayTransport(socket, channel)
      } catch {
        socket.cancel()
        try Task.checkCancellation()
        throw error
      }
    } onCancel: {
      socket.cancel()
    }
  }
}

/// A WebSocket connection to the relay.
final class RelaySocket: Sendable {
  enum Message: Equatable {
    case text(String)
    case data(Data)
  }

  private let connection: NWConnection
  private let heart = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)

  init(to relay: RelayAddress, name: String) {
    let tcp = NWProtocolTCP.Options()
    tcp.noDelay = true
    tcp.connectionTimeout = 15
    let isSecure = relay.url.scheme == "wss"
    let parameters = NWParameters(tls: isSecure ? NWProtocolTLS.Options() : nil, tcp: tcp)
    parameters.defaultProtocolStack.applicationProtocols.insert(Self.options(name), at: 0)
    connection = NWConnection(to: .url(relay.url), using: parameters)
  }

  private static func options(_ name: String) -> NWProtocolWebSocket.Options {
    let options = NWProtocolWebSocket.Options()
    options.autoReplyPing = true
    options.maximumMessageSize = Framing.maximumBodySize + 1_024
    options.setSubprotocols([name])
    return options
  }

  deinit { cancel() }

  func open(within timeout: Duration) async throws {
    let answer = OSAllocatedUnfairLock<CheckedContinuation<Void, any Error>?>(initialState: nil)
    @Sendable func finish(_ result: Result<Void, any Error>) {
      let continuation = answer.withLock { waiting in
        defer { waiting = nil }
        return waiting
      }
      continuation?.resume(with: result)
    }
    connection.stateUpdateHandler = { state in
      switch state {
      case .ready: finish(.success(()))
      // It would go on trying, but players should know.
      case .waiting, .failed: finish(.failure(PeerError.offline))
      case .cancelled: finish(.failure(PeerError.offline))
      default: break
      }
    }
    try await closing(after: timeout) { [connection] in
      try await withCheckedThrowingContinuation { continuation in
        answer.withLock { $0 = continuation }
        connection.start(queue: .global(qos: .userInitiated))
      }
    }
    // Keeps the connection open while a host waits for its guest.
    let task = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(20))
        guard !Task.isCancelled, let self else { return }
        ping()
      }
    }
    heart.withLock { $0 = task }
  }

  /// Runs `work`, and closes the connection if that takes too long, which makes `work` fail.
  func closing<Value: Sendable>(
    after timeout: Duration, _ work: @Sendable () async throws -> Value
  ) async throws -> Value {
    let timer = Task { [weak self] in
      try await Task.sleep(for: timeout)
      self?.cancel()
    }
    defer { timer.cancel() }
    return try await work()
  }

  func receive() async throws -> Message {
    try await withCheckedThrowingContinuation { continuation in
      connection.receiveMessage { data, context, _, error in
        let metadata =
          context?.protocolMetadata(definition: NWProtocolWebSocket.definition)
          as? NWProtocolWebSocket.Metadata
        switch metadata?.opcode {
        case .binary where error == nil: continuation.resume(returning: .data(data ?? Data()))
        case .text where error == nil:
          let text = String(decoding: data ?? Data(), as: UTF8.self)
          continuation.resume(returning: .text(text))
        // Closed by the relay, or lost. Either way the other phone has to be found again.
        default: continuation.resume(throwing: PeerError.disconnected)
        }
      }
    }
  }

  func send(_ data: Data) {
    send(data, .binary)
  }

  private func ping() {
    let metadata = NWProtocolWebSocket.Metadata(opcode: .ping)
    metadata.setPongHandler(.global()) { _ in }
    let context = NWConnection.ContentContext(identifier: "ping", metadata: [metadata])
    connection.send(content: Data(), contentContext: context, completion: .idempotent)
  }

  /// Delivers what was sent before, and then closes.
  func close() {
    let metadata = NWProtocolWebSocket.Metadata(opcode: .close)
    metadata.closeCode = .protocolCode(.normalClosure)
    let context = NWConnection.ContentContext(identifier: "close", metadata: [metadata])
    connection.send(
      content: nil, contentContext: context, isComplete: true,
      completion: .contentProcessed { [connection] _ in
        // Lets the last messages leave first.
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { connection.cancel() }
      })
    DispatchQueue.global().asyncAfter(deadline: .now() + 2) { [connection] in connection.cancel() }
  }

  func cancel() {
    heart.withLock { $0?.cancel() }
    connection.cancel()
  }

  private func send(_ data: Data, _ opcode: NWProtocolWebSocket.Opcode) {
    let metadata = NWProtocolWebSocket.Metadata(opcode: opcode)
    let context = NWConnection.ContentContext(identifier: "message", metadata: [metadata])
    connection.send(
      content: data, contentContext: context, isComplete: true, completion: .idempotent)
  }
}

/// A connection to the other phone through the relay.
final class RelayTransport: ByteTransport {
  let events: AsyncStream<TransportEvent>
  private let continuation: AsyncStream<TransportEvent>.Continuation
  private let socket: RelaySocket
  private let reader: Task<Void, Never>
  /// Sealing numbers the messages, so sealing and sending are one step.
  private let outgoing: OSAllocatedUnfairLock<SealedChannel>
  private let isClosing = OSAllocatedUnfairLock(initialState: false)

  init(_ socket: RelaySocket, _ channel: SealedChannel) {
    self.socket = socket
    outgoing = OSAllocatedUnfairLock(initialState: channel)
    let (events, continuation) = AsyncStream<TransportEvent>.makeStream()
    (self.events, self.continuation) = (events, continuation)
    reader = Task {
      var incoming = channel
      var problem: PeerError?
      while true {
        do {
          guard case .data(let data) = try await socket.receive() else {
            throw PeerError.malformedMessage
          }
          continuation.yield(.received(try incoming.open(data)))
        } catch {
          problem = error as? PeerError
          break
        }
      }
      continuation.yield(.closed(problem))
      continuation.finish()
      socket.cancel()
    }
  }

  deinit {
    if !isClosing.withLock({ $0 }) { socket.cancel() }
  }

  func send(_ data: Data) {
    outgoing.withLock { channel in
      // Fails only for data that is far too long, which is never sent.
      if let sealed = try? channel.seal(data) { socket.send(sealed) }
    }
  }

  func close() {
    isClosing.withLock { $0 = true }
    socket.close()
  }
}

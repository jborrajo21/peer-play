import Foundation
import GameCore
import Network
import os

/// The rules of a room on the relay, as in `relay/room.js`. A test compares the two.
struct RelayRoom<ID: Equatable> {
  struct Member: Equatable {
    let id: ID
    let role: Player
    var isPaired = false
  }

  private(set) var members: [Member] = []

  /// Returns whom to disconnect, and whom the new one is paired with.
  mutating func join(_ id: ID, as role: Player) -> (closed: [ID], partner: ID?) {
    let closed = members.filter { $0.role == role || $0.isPaired }.map(\.id)
    members.removeAll { closed.contains($0.id) }
    for index in members.indices { members[index].isPaired = true }
    let partner = members.first?.id
    members.append(Member(id: id, role: role, isPaired: partner != nil))
    return (closed, partner)
  }

  /// Returns whom to disconnect.
  mutating func leave(_ id: ID) -> [ID] {
    guard let member = members.first(where: { $0.id == id }) else { return [] }
    let closed = member.isPaired ? members.filter { $0.id != id && $0.isPaired }.map(\.id) : []
    members.removeAll { $0.id == id || closed.contains($0.id) }
    return closed
  }

  func partner(of id: ID) -> ID? {
    guard members.contains(where: { $0.id == id && $0.isPaired }) else { return nil }
    return members.first { $0.id != id && $0.isPaired }?.id
  }
}

/// A relay on this device, so that tests can play online without the internet.
public final class LocalRelay: Sendable {
  private struct State {
    var rooms: [String: RelayRoom<ObjectIdentifier>] = [:]
    var connections: [ObjectIdentifier: (connection: NWConnection, room: String)] = [:]
    var seen = Data()
    var closedUntil = ContinuousClock.now
  }

  private let listener: NWListener
  private let queue = DispatchQueue(label: "LocalRelay")
  private let state = OSAllocatedUnfairLock(uncheckedState: State())

  private let recordsMessages: Bool

  /// `answersPings` can be turned off, to act like a connection that died without a word.
  public init(recordsMessages: Bool = false, answersPings: Bool = true) throws {
    self.recordsMessages = recordsMessages
    let options = NWProtocolWebSocket.Options()
    options.autoReplyPing = answersPings
    options.setClientRequestHandler(queue) { names, _ in
      .init(status: names.count == 1 ? .accept : .reject, subprotocol: names.first)
    }
    let parameters = NWParameters.tcp
    parameters.requiredInterfaceType = .loopback
    parameters.defaultProtocolStack.applicationProtocols.insert(options, at: 0)
    listener = try NWListener(using: parameters)
  }

  /// Returns the address to connect to.
  public func start() async throws -> RelayAddress {
    listener.newConnectionHandler = { [weak self] in self?.accept($0) }
    let states = AsyncStream<NWListener.State> { continuation in
      listener.stateUpdateHandler = { continuation.yield($0) }
    }
    listener.start(queue: queue)
    for await state in states {
      switch state {
      case .ready:
        if let port = listener.port, let address = RelayAddress("ws://127.0.0.1:\(port)") {
          return address
        }
        throw PeerError.offline
      case .failed, .cancelled: throw PeerError.offline
      default: break
      }
    }
    throw PeerError.offline
  }

  public func stop() {
    listener.cancel()
    disconnectAll()
  }

  /// As if the relay restarted, which takes `outage`.
  public func disconnectAll(outage: Duration = .zero) {
    let connections = state.withLockUnchecked { state in
      state.closedUntil = .now + outage
      defer { (state.connections, state.rooms) = ([:], [:]) }
      return state.connections.values.map(\.connection)
    }
    for connection in connections { connection.cancel() }
  }

  /// Everything that passed through if it is recorded, to check what a relay could read.
  var seen: Data { state.withLockUnchecked { $0.seen } }

  private func accept(_ connection: NWConnection) {
    guard state.withLockUnchecked({ $0.closedUntil <= .now }) else { return connection.cancel() }
    connection.stateUpdateHandler = { [weak self, weak connection] state in
      guard let self, let connection else { return }
      switch state {
      case .ready: join(connection)
      case .failed, .cancelled: leave(connection)
      default: break
      }
    }
    connection.start(queue: queue)
  }

  private func join(_ connection: NWConnection) {
    let metadata =
      connection.metadata(definition: NWProtocolWebSocket.definition)
      as? NWProtocolWebSocket.Metadata
    let parts = (metadata?.selectedSubprotocol ?? "").split(separator: ".").map(String.init)
    guard parts.count == 3, parts[0] == "peerplay", let role = Player(rawValue: parts[2]) else {
      return connection.cancel()
    }
    let id = ObjectIdentifier(connection)
    let (closed, partner) = state.withLockUnchecked { state in
      let result = state.rooms[parts[1], default: .init()].join(id, as: role)
      state.connections[id] = (connection, parts[1])
      return (
        result.closed.compactMap { state.connections.removeValue(forKey: $0)?.connection },
        result.partner.flatMap { state.connections[$0]?.connection }
      )
    }
    for old in closed { old.cancel() }
    if let partner {
      send(Data("ready".utf8), .text, to: partner)
      send(Data("ready".utf8), .text, to: connection)
    }
    receive(from: connection)
  }

  private func leave(_ connection: NWConnection) {
    let id = ObjectIdentifier(connection)
    let closed = state.withLockUnchecked { state -> [NWConnection] in
      guard let room = state.connections.removeValue(forKey: id)?.room else { return [] }
      let others = state.rooms[room]?.leave(id) ?? []
      return others.compactMap { state.connections.removeValue(forKey: $0)?.connection }
    }
    for other in closed { other.cancel() }
  }

  private func receive(from connection: NWConnection) {
    connection.receiveMessage { [weak self] data, context, _, error in
      guard let self else { return }
      let metadata =
        context?.protocolMetadata(definition: NWProtocolWebSocket.definition)
        as? NWProtocolWebSocket.Metadata
      guard error == nil, let metadata, metadata.opcode != .close else {
        leave(connection)
        return connection.cancel()
      }
      if metadata.opcode == .binary, let data {
        let id = ObjectIdentifier(connection)
        let partner = state.withLockUnchecked { state -> NWConnection? in
          if recordsMessages { state.seen += data }
          guard let room = state.connections[id]?.room else { return nil }
          return state.rooms[room]?.partner(of: id).flatMap { state.connections[$0]?.connection }
        }
        if let partner { send(data, .binary, to: partner) }
      }
      receive(from: connection)
    }
  }

  private func send(
    _ data: Data, _ opcode: NWProtocolWebSocket.Opcode, to connection: NWConnection
  ) {
    let metadata = NWProtocolWebSocket.Metadata(opcode: opcode)
    let context = NWConnection.ContentContext(identifier: "message", metadata: [metadata])
    connection.send(
      content: data, contentContext: context, isComplete: true, completion: .idempotent)
  }
}

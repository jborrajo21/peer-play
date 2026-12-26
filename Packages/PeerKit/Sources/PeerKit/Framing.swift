import Foundation

/// Messages on the wire: a 4-byte big-endian length, then that many bytes of JSON.
public enum Framing {
  public static let maximumBodySize = 256 * 1024
  static let headerSize = 4

  public static func encode(_ envelope: Envelope) throws -> Data {
    let body = try JSONEncoder().encode(envelope)
    guard body.count <= maximumBodySize else { throw PeerError.messageTooLarge(body.count) }
    var frame = Data(withUnsafeBytes(of: UInt32(body.count).bigEndian, Array.init))
    frame.append(body)
    return frame
  }
}

/// Rebuilds messages from a byte stream that may be split at any point.
public struct FrameDecoder: Sendable {
  private var buffer = Data()

  private let version: Int

  public init(version: Int = Envelope.currentVersion) {
    self.version = version
  }

  public mutating func append(_ data: Data) {
    buffer.append(data)
  }

  /// The next complete message, or nil if more bytes are needed. After an error the stream
  /// can no longer be trusted, so the connection must be closed.
  public mutating func next() throws -> Envelope? {
    guard buffer.count >= Framing.headerSize else { return nil }
    let size = buffer.prefix(Framing.headerSize).reduce(0) { $0 << 8 | Int($1) }
    guard size <= Framing.maximumBodySize else { throw PeerError.messageTooLarge(size) }
    guard buffer.count >= Framing.headerSize + size else { return nil }
    let body = Data(buffer.dropFirst(Framing.headerSize).prefix(size))
    buffer = Data(buffer.dropFirst(Framing.headerSize + size))
    return try decode(body)
  }

  private func decode(_ body: Data) throws -> Envelope {
    // Read the version alone first: other fields may have changed between versions.
    struct Version: Decodable { let protocolVersion: Int }
    let decoder = JSONDecoder()
    guard let received = try? decoder.decode(Version.self, from: body) else {
      throw PeerError.malformedMessage
    }
    guard received.protocolVersion == version else {
      throw PeerError.versionMismatch(theirs: received.protocolVersion)
    }
    guard let envelope = try? decoder.decode(Envelope.self, from: body) else {
      throw PeerError.malformedMessage
    }
    return envelope
  }
}

import Foundation

public enum TransportEvent: Equatable, Sendable {
  case received(Data)
  /// Always the last event. The error is nil when the connection ended normally.
  case closed(PeerError?)
}

/// An ordered, reliable stream of bytes to the other phone.
public protocol ByteTransport: Sendable {
  /// Supports a single reader.
  var events: AsyncStream<TransportEvent> { get }
  func send(_ data: Data)
  /// Delivers bytes already passed to `send`, then closes.
  func close()
}

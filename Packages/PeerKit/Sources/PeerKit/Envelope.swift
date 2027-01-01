import Foundation

public struct Envelope: Codable, Equatable, Sendable {
  public enum Kind: String, Codable, CaseIterable, Sendable {
    case hello, roster, start, move, snapshot, event, ping, pong, bye
  }

  public static let currentVersion = 3

  public var protocolVersion: Int
  public var sessionID: UUID
  public var sequence: Int
  public var kind: Kind
  public var payload: Data

  public init(
    protocolVersion: Int = Envelope.currentVersion, sessionID: UUID, sequence: Int, kind: Kind,
    payload: Data = Data()
  ) {
    self.protocolVersion = protocolVersion
    self.sessionID = sessionID
    self.sequence = sequence
    self.kind = kind
    self.payload = payload
  }
}

public enum PeerError: Error, Equatable, Sendable {
  case messageTooLarge(Int)
  case malformedMessage
  case versionMismatch(theirs: Int)
  case wrongCode
  case permissionDenied
  case timedOut
  case disconnected
  case network(String)
}

public enum PeerError: Error, Equatable, Sendable {
  case messageTooLarge(Int)
  case malformedMessage
  case versionMismatch(theirs: Int)
  case wrongCode
  case permissionDenied
  case timedOut
  case disconnected
  /// The other phone is not part of the session this phone is returning to.
  case unknownSession
  /// Everyone who can play together is there, or they have begun a match.
  case tableFull
  /// The relay for playing online cannot be reached.
  case offline
  case network(String)
}

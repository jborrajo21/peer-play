import PeerKit
import Testing

@testable import PeerPlay

@Test func aVersionMismatchTellsThePlayerToUpdate() {
  #expect(PeerError.versionMismatch(theirs: 2).title == "Update the app")
}

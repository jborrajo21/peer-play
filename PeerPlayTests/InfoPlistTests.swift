import Foundation
import PeerKit
import Testing

@Test func appDeclaresThePeerService() {
  #expect(PeerService.isDeclared(in: Bundle.main.infoDictionary ?? [:]))
}

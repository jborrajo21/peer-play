import Foundation
import Testing

@testable import PeerKit

@Test func radioSeemsOffOnlyWhenThePeerInterfaceIsDown() {
  #expect(WiFiRadio.seemsOff(interfaces: [("awdl0", 0), ("en0", IFF_UP)]))
  #expect(!WiFiRadio.seemsOff(interfaces: [("awdl0", IFF_UP), ("en0", 0)]))
  #expect(!WiFiRadio.seemsOff(interfaces: [("en0", 0)]))
  _ = WiFiRadio.seemsOff
}

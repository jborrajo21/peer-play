import Testing

@testable import PeerKit

@Test func declarationNeedsBothTheServiceAndAReason() {
  let services = ["_duogames._tcp"]
  #expect(
    PeerService.isDeclared(in: [
      "NSBonjourServices": services, "NSLocalNetworkUsageDescription": "Find players",
    ]))
  #expect(!PeerService.isDeclared(in: ["NSBonjourServices": services]))
  #expect(!PeerService.isDeclared(in: ["NSLocalNetworkUsageDescription": "Find players"]))
  #expect(!PeerService.isDeclared(in: [:]))
}

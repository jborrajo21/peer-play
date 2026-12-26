import Foundation
import Testing

@testable import GameCore

@Test("S9-01: mirroring a handoff twice gives the original")
func mirroringTwice() {
  var generator = SplitMix64(seed: 9)
  func number(_ range: Double) -> Double {
    Double(generator.next(below: 1_025)) / 1_024 * 2 * range - range
  }
  for id in 0..<1_000 {
    let handoff = Handoff(
      id: id, x: Double(generator.next(below: 1_025)) / 1_024, vx: number(4), vy: number(4))
    #expect(handoff.mirrored.mirrored == handoff)
  }
  // The other phone is turned around, so left becomes right, and leaving becomes entering.
  let leaving = Handoff(id: 1, x: 0.25, vx: 0.5, vy: -2)
  #expect(leaving.mirrored == Handoff(id: 1, x: 0.75, vx: -0.5, vy: 2))
}

@Test("S9-02: copies and old handoffs are ignored")
func ledger() throws {
  var (sender, receiver) = (HandoffLedger(), HandoffLedger())
  sender.begin(round: 1)
  receiver.begin(round: 1)
  func handoff(_ id: Int) -> Handoff { Handoff(id: id, x: 0.5, vx: 0, vy: 1) }
  func accepted(_ ledger: inout HandoffLedger, _ handoff: Handoff) throws -> Bool {
    try ledger.accept(handoff)
  }
  let first = handoff(sender.nextID())
  var results = try [accepted(&receiver, first), accepted(&receiver, first)]
  let second = handoff(receiver.nextID())
  results += try [second, second, first].map { try accepted(&sender, $0) }
  #expect(results == [true, false, true, false, false])

  let late = handoff(sender.nextID())
  sender.begin(round: 2)
  receiver.begin(round: 2)
  let fresh = handoff(sender.nextID())
  #expect(try [late, second, fresh].map { try accepted(&receiver, $0) } == [false, false, true])

  // If one was lost, the phones have to connect again.
  _ = sender.nextID()
  let afterGap = handoff(sender.nextID())
  #expect(throws: HandoffError.self) { try accepted(&receiver, afterGap) }
}

@Test(arguments: [#"{"id":1,"x":1.5,"vx":0,"vy":0}"#, #"{"id":1,"x":-0.1,"vx":0,"vy":0}"#])
func impossibleHandoffsAreRefused(json: String) {
  #expect(throws: DecodingError.self) {
    try JSONDecoder().decode(Handoff.self, from: Data(json.utf8))
  }
}

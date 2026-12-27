import Foundation
import GameCore
import Testing

@testable import PeerKit

private let session = UUID()

private func drain(_ decoder: inout FrameDecoder) throws -> [Envelope] {
  var messages: [Envelope] = []
  while let message = try decoder.next() { messages.append(message) }
  return messages
}

private func samples() -> [Envelope] {
  Envelope.Kind.allCases.enumerated().map { index, kind in
    Envelope(
      sessionID: session, sequence: index, kind: kind,
      payload: Data(repeating: UInt8(index), count: index * 40))
  }
}

private func rawFrame(_ body: Data) -> Data {
  Data(withUnsafeBytes(of: UInt32(body.count).bigEndian, Array.init)) + body
}

@Test(
  "S1-01: every envelope kind survives encoding and decoding", arguments: Envelope.Kind.allCases)
func roundTrip(kind: Envelope.Kind) throws {
  let original = Envelope(
    sessionID: session, sequence: 7, kind: kind, payload: Data([0, 1, 255]))
  var decoder = FrameDecoder()
  decoder.append(try Framing.encode(original))
  #expect(try drain(&decoder) == [original])
}

@Test("S1-02: chunking does not change the decoded messages")
func chunking() throws {
  let expected = samples()
  let stream = try expected.reduce(into: Data()) { $0.append(try Framing.encode($1)) }

  var whole = FrameDecoder()
  whole.append(stream)
  #expect(try drain(&whole) == expected)

  var bytewise = FrameDecoder()
  var received: [Envelope] = []
  for byte in stream {
    bytewise.append(Data([byte]))
    received += try drain(&bytewise)
  }
  #expect(received == expected)

  for seed in 0..<100 {
    var generator = SplitMix64(seed: UInt64(seed))
    var decoder = FrameDecoder()
    var received: [Envelope] = []
    var rest = stream
    while !rest.isEmpty {
      let size = min(rest.count, 1 + generator.next(below: 300))
      decoder.append(Data(rest.prefix(size)))
      rest = Data(rest.dropFirst(size))
      received += try drain(&decoder)
    }
    #expect(received == expected)
  }
}

@Test func oversizedLengthIsRejectedFromTheHeaderAlone() {
  var decoder = FrameDecoder()
  decoder.append(Data([0x00, 0x04, 0x00, 0x01]))
  #expect(throws: PeerError.messageTooLarge(262_145)) { try decoder.next() }
}

@Test func largestAllowedLengthWaitsForItsBody() throws {
  var decoder = FrameDecoder()
  decoder.append(Data([0x00, 0x04, 0x00, 0x00]))
  #expect(try decoder.next() == nil)
}

@Test func oversizedMessagesAreNotSent() {
  let envelope = Envelope(
    sessionID: session, sequence: 0, kind: .event, payload: Data(count: 256 * 1024))
  #expect(throws: PeerError.self) { try Framing.encode(envelope) }
}

@Test func badBodiesGiveTypedErrors() {
  for body in ["", "{", "[]", #"{"protocolVersion":\#(Envelope.currentVersion)}"#] {
    var decoder = FrameDecoder()
    decoder.append(rawFrame(Data(body.utf8)))
    #expect(throws: PeerError.malformedMessage) { try decoder.next() }
  }
}

@Test func anotherVersionIsRecognisedEvenIfItsFieldsChanged() {
  var decoder = FrameDecoder()
  decoder.append(rawFrame(Data(#"{"protocolVersion":9,"new":true}"#.utf8)))
  #expect(throws: PeerError.versionMismatch(theirs: 9)) { try decoder.next() }
}

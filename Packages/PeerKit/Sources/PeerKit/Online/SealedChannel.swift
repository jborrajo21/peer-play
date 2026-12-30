import CryptoKit
import Foundation
import GameCore

/// Encrypts one connection through the relay, in both directions.
///
/// Both phones first send random bytes, which together make new keys for every connection. So
/// nothing from an earlier one can be sent again. Messages are numbered, so none can be left out,
/// repeated or swapped.
struct SealedChannel: Sendable {
  static let greetingSize = 32

  private let sending: SymmetricKey
  private let receiving: SymmetricKey
  private var sent: UInt64 = 0
  private var received: UInt64 = 0

  init(key: SymmetricKey, me: Player, mine: Data, theirs: Data) {
    let salt = me == .host ? mine + theirs : theirs + mine
    func derived(from sender: Player) -> SymmetricKey {
      HKDF<SHA256>.deriveKey(
        inputKeyMaterial: key, salt: salt, info: Data("PeerPlay \(sender.rawValue)".utf8),
        outputByteCount: 32)
    }
    (sending, receiving) = (derived(from: me), derived(from: me.other))
  }

  static func greeting() -> Data {
    SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
  }

  mutating func seal(_ data: Data) throws -> Data {
    let box = try ChaChaPoly.seal(data, using: sending, nonce: Self.nonce(sent))
    sent += 1
    return box.ciphertext + box.tag
  }

  mutating func open(_ data: Data) throws -> Data {
    guard data.count >= 16 else { throw PeerError.malformedMessage }
    do {
      let box = try ChaChaPoly.SealedBox(
        nonce: Self.nonce(received), ciphertext: data.dropLast(16), tag: data.suffix(16))
      let opened = try ChaChaPoly.open(box, using: receiving)
      received += 1
      return opened
    } catch { throw PeerError.malformedMessage }
  }

  private static func nonce(_ number: UInt64) throws -> ChaChaPoly.Nonce {
    try ChaChaPoly.Nonce(data: Data(count: 4) + withUnsafeBytes(of: number.bigEndian) { Data($0) })
  }
}

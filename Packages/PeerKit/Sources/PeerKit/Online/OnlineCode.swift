import CommonCrypto
import CryptoKit
import Foundation

/// What two players share to meet online. One sees it, and sends it to the other.
///
/// It is long because the relay is open to anyone: both the room and the key that protects the
/// messages come from it. The relay only learns the name of the room.
public struct OnlineCode: Equatable, Sendable {
  /// Without letters and digits that look alike.
  static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
  static let length = 12

  /// Without separators.
  let letters: String

  /// Accepts what people type: small letters, spaces and dashes.
  public init?(_ text: String) {
    let letters = text.uppercased().filter { !$0.isWhitespace && !"-–—".contains($0) }
    guard letters.count == Self.length, letters.allSatisfy(Self.alphabet.contains) else {
      return nil
    }
    self.letters = letters
  }

  public static func random() -> OnlineCode {
    var letters = ""
    for _ in 0..<length { letters.append(alphabet[Int.random(in: 0..<alphabet.count)]) }
    // Made of the right letters, so it is always valid.
    return OnlineCode(letters)!
  }

  /// In three groups, which are easier to read.
  public var text: String {
    stride(from: 0, to: Self.length, by: 4).map { start in
      String(letters.dropFirst(start).prefix(4))
    }.joined(separator: "-")
  }

  /// Slow to compute on purpose, so that trying codes against a room's name is hopeless.
  /// Takes about a tenth of a second, so not for the main thread.
  func secrets() -> OnlineSecrets {
    let salt = Array("PeerPlay online 1".utf8)
    var bytes = [UInt8](repeating: 0, count: 64)
    let status = CCKeyDerivationPBKDF(
      CCPBKDFAlgorithm(kCCPBKDF2), letters, letters.utf8.count, salt, salt.count,
      CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA512), 200_000, &bytes, bytes.count)
    precondition(status == kCCSuccess, "These parameters are always valid")
    return OnlineSecrets(
      room: bytes[0..<16].map { byte in
        let digits = String(byte, radix: 16)
        return digits.count == 1 ? "0" + digits : digits
      }.joined(),
      key: SymmetricKey(data: bytes[32..<64]))
  }
}

struct OnlineSecrets: Equatable, Sendable {
  /// The name of the room on the relay.
  let room: String
  /// Never leaves the phone.
  let key: SymmetricKey
}

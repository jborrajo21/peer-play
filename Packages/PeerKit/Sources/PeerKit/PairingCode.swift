import CryptoKit
import Foundation

/// The six digits the host shows and the guest types.
///
/// It stops people joining by accident. It is too short to stop a determined attacker.
public struct PairingCode: Equatable, Sendable {
  public let digits: String

  public init?(_ digits: String) {
    guard digits.count == 6, digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
    self.digits = digits
  }

  private init(value: Int) {
    let text = String(value)
    digits = String(repeating: "0", count: 6 - text.count) + text
  }

  public static func random() -> PairingCode {
    PairingCode(value: Int.random(in: 0...999_999))
  }

  /// The TLS pre-shared key both phones derive from the code.
  var key: Data {
    let secret = SymmetricKey(data: Data(digits.utf8))
    let code = HMAC<SHA256>.authenticationCode(for: Data("PeerPlay pairing 1".utf8), using: secret)
    return Data(code)
  }
}

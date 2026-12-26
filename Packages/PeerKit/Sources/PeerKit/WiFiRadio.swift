import Foundation

/// Whether the Wi-Fi switch is on, whatever network the phone has joined, if any.
///
/// iOS has no API for this, so it is inferred from the peer-to-peer interface (awdl0).
/// Treat it as a hint: show advice, but never block pairing because of it.
public enum WiFiRadio {
  public static var seemsOff: Bool {
    var list: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&list) == 0 else { return false }
    defer { freeifaddrs(list) }
    let interfaces = sequence(first: list, next: { $0?.pointee.ifa_next })
      .compactMap { $0?.pointee }
      .map { (name: String(cString: $0.ifa_name), flags: Int32(bitPattern: $0.ifa_flags)) }
    return seemsOff(interfaces: interfaces)
  }

  static func seemsOff(interfaces: [(name: String, flags: Int32)]) -> Bool {
    let peerToPeer = interfaces.filter { $0.name == "awdl0" }
    return !peerToPeer.isEmpty && peerToPeer.allSatisfy { $0.flags & IFF_UP == 0 }
  }
}

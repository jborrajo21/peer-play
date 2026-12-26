/// How phones running the app find each other.
public enum PeerService {
  public static let bonjourType = "_duogames._tcp"

  /// The key of the session ID in the advertised record.
  static let sessionKey = "session"

  /// Whether an app's Info.plist has the entries iOS needs before it allows discovery.
  /// Without them, browsing and advertising fail at run time.
  public static func isDeclared(in infoDictionary: [String: Any]) -> Bool {
    let services = infoDictionary["NSBonjourServices"] as? [String] ?? []
    let reason = infoDictionary["NSLocalNetworkUsageDescription"] as? String ?? ""
    return services.contains(bonjourType) && !reason.isEmpty
  }
}

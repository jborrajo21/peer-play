import Foundation
import Network
import Security

/// Network settings shared by the listener, browser and connection.
enum PeerParameters {
  static func secured(by code: PairingCode) -> NWParameters {
    let tls = NWProtocolTLS.Options()
    let options = tls.securityProtocolOptions
    sec_protocol_options_add_pre_shared_key(
      options, dispatchData(code.key), dispatchData(Data("PeerPlay".utf8)))
    // Network framework supports pre-shared keys only with TLS 1.2 cipher suites.
    sec_protocol_options_append_tls_ciphersuite(
      options, tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
    sec_protocol_options_set_max_tls_protocol_version(options, .TLSv12)
    return peerToPeer(NWParameters(tls: tls, tcp: tcp()))
  }

  static func browsing() -> NWParameters {
    peerToPeer(NWParameters(tls: nil, tcp: tcp()))
  }

  private static func tcp() -> NWProtocolTCP.Options {
    let options = NWProtocolTCP.Options()
    options.noDelay = true
    // Notice within about ten seconds that the other phone has gone.
    options.enableKeepalive = true
    options.keepaliveIdle = 4
    options.keepaliveInterval = 2
    options.keepaliveCount = 3
    return options
  }

  private static func peerToPeer(_ parameters: NWParameters) -> NWParameters {
    parameters.includePeerToPeer = true
    return parameters
  }

  private static func dispatchData(_ data: Data) -> dispatch_data_t {
    data.withUnsafeBytes { DispatchData(bytes: $0) } as dispatch_data_t
  }
}

extension PeerError {
  /// What either phone sees when the two derived different keys.
  private static let keyMismatches = [
    errSSLPeerBadRecordMac, errSSLPeerDecryptionFail, errSSLPeerDecryptError, errSSLBadRecordMac,
    errSSLDecryptionFail,
  ]

  init(_ error: NWError) {
    switch error {
    case .dns(let code) where code == DNSServiceErrorType(kDNSServiceErr_PolicyDenied):
      self = .permissionDenied
    case .tls(let status) where Self.keyMismatches.contains(status):
      self = .wrongCode
    default:
      self = .network(String(describing: error))
    }
  }
}

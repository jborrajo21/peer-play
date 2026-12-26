import Foundation

/// Conditions that UI tests cannot create for real. Set with `-simulate <name>`.
enum Simulation: String {
  case permissionDenied, wifiOff

  static var current: Simulation? {
    #if DEBUG
      UserDefaults.standard.string(forKey: "simulate").flatMap(Simulation.init)
    #else
      nil
    #endif
  }
}

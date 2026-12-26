import Foundation

/// Who is playing. The ID never changes, so renaming keeps an opponent's history.
public struct PlayerIdentity: Codable, Equatable, Sendable {
  public let id: UUID
  public var name: String

  public init(id: UUID, name: String) {
    self.id = id
    self.name = name
  }
}

public struct IdentityStore {
  private static let idKey = "player.id"
  private static let nameKey = "player.name"
  private let defaults: UserDefaults

  public init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }

  public func load(defaultName: String) -> PlayerIdentity {
    let id = defaults.string(forKey: Self.idKey).flatMap(UUID.init) ?? UUID()
    defaults.set(id.uuidString, forKey: Self.idKey)
    return PlayerIdentity(id: id, name: defaults.string(forKey: Self.nameKey) ?? defaultName)
  }

  /// Returns the name as stored: trimmed, at most 20 characters, unchanged if left empty.
  public func rename(_ identity: PlayerIdentity, to name: String) -> PlayerIdentity {
    let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
    guard !trimmed.isEmpty else { return identity }
    defaults.set(trimmed, forKey: Self.nameKey)
    return PlayerIdentity(id: identity.id, name: trimmed)
  }
}

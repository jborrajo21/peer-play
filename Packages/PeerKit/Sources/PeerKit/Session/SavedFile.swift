import Foundation

public enum LoadResult<Value: Equatable>: Equatable {
  case nothing
  case loaded(Value)
  /// The file was damaged or from another version, and has been set aside.
  case discarded
}

/// One JSON file with a format number, always replaced in a single step.
struct SavedFile<Value: Codable & Equatable> {
  private struct Contents: Codable {
    let format: Int
    let value: Value
  }

  let url: URL
  let format: Int

  func save(_ value: Value) throws {
    let folder = url.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let data = try JSONEncoder().encode(Contents(format: format, value: value))
    try data.write(to: url, options: .atomic)
  }

  func load() -> LoadResult<Value> {
    guard let data = try? Data(contentsOf: url) else { return .nothing }
    guard let contents = try? JSONDecoder().decode(Contents.self, from: data),
      contents.format == format
    else {
      setAside()
      return .discarded
    }
    return .loaded(contents.value)
  }

  /// Whether a file is there but cannot be read, for example while the phone is locked.
  var isUnreadable: Bool {
    FileManager.default.fileExists(atPath: url.path) && (try? Data(contentsOf: url)) == nil
  }

  private func setAside() {
    let copy = url.appendingPathExtension("damaged")
    try? FileManager.default.removeItem(at: copy)
    try? FileManager.default.moveItem(at: url, to: copy)
  }

  func delete() {
    try? FileManager.default.removeItem(at: url)
  }
}

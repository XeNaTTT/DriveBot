import Foundation

/// Crash-safe startup marker surviving native EXC_BAD_ACCESS / watchdog kills.
/// Stored separately from ALL Classic Room Rallye keys and files.
final class GodotSafeBootMarker {
  struct Record: Codable, Equatable {
    var engineID: String
    var startedAtEpoch: TimeInterval
    var confirmed: Bool
    var cleanBackgroundOrExit: Bool
    var failureCount: Int
    var lastStatus: String
  }

  static let defaultsKey = "room_rallye.godot_exp.safe_boot.v1"
  static let fallbackNoticeGerman =
    "Der experimentelle Spielmodus konnte nicht erfolgreich gestartet werden. Room Rallye wurde im Classic-Modus geöffnet."

  private let defaults: UserDefaults
  private let markerURL: URL

  init(defaults: UserDefaults = .standard, directory: URL? = nil) {
    self.defaults = defaults
    let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    self.markerURL = base.appendingPathComponent("godot_exp_safe_boot_marker.json")
  }

  /// Returns true when the previous launch crashed before confirming camera + tracking + first frame.
  func previousLaunchFailed() -> Bool {
    guard let record = load() else { return false }
    return !record.confirmed && !record.cleanBackgroundOrExit
  }

  /// Step 1: Write marker BEFORE initializing Godot / ARKit.
  func beginLaunch(engineID: String = "godot-arkit-exp", now: TimeInterval = Date().timeIntervalSince1970) {
    let prev = load()
    let failures = (prev != nil && !prev!.confirmed && !prev!.cleanBackgroundOrExit) ? (prev!.failureCount + 1) : (prev?.failureCount ?? 0)
    save(Record(
      engineID: engineID,
      startedAtEpoch: now,
      confirmed: false,
      cleanBackgroundOrExit: false,
      failureCount: failures,
      lastStatus: "booting"
    ))
  }

  /// Step 2: Confirm ONLY after camera frame + normal AR tracking + first rendered frame succeed.
  func confirmHealthy() {
    guard var record = load() else { return }
    record.confirmed = true
    record.cleanBackgroundOrExit = false
    record.failureCount = 0
    record.lastStatus = "healthy"
    save(record)
  }

  /// Distinguishes normal iOS backgrounding / manual termination from a native crash.
  func markCleanBackgroundOrExit() {
    guard var record = load() else { return }
    record.cleanBackgroundOrExit = true
    record.lastStatus = "clean_exit"
    save(record)
  }

  func resetForClassicRecovery() {
    defaults.removeObject(forKey: Self.defaultsKey)
    try? FileManager.default.removeItem(at: markerURL)
  }

  func load() -> Record? {
    if let data = try? Data(contentsOf: markerURL),
       let decoded = try? JSONDecoder().decode(Record.self, from: data) {
      return decoded
    }
    if let data = defaults.data(forKey: Self.defaultsKey),
       let decoded = try? JSONDecoder().decode(Record.self, from: data) {
      return decoded
    }
    return nil
  }

  private func save(_ record: Record) {
    guard let data = try? JSONEncoder().encode(record) else { return }
    defaults.set(data, forKey: Self.defaultsKey)
    let dir = markerURL.deletingLastPathComponent()
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try? data.write(to: markerURL, options: .atomic)
  }
}

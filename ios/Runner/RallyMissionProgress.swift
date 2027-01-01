import Foundation

struct RallyGiverProgress: Codable, Sendable, Equatable {
  var completedCount: Int = 0
  var level: Int = 1

  mutating func recordCompletion() {
    completedCount += 1
    level = Int(rrMissionGiverLevel(Int32(completedCount)))
  }
}

struct RallyMissionProgressSnapshot: Codable, Sendable {
  var schemaVersion: Int = 1
  var giverProgress: [String: RallyGiverProgress] = [:]
  var totalCompleted: Int = 0
  var completedByTemplate: [String: Int] = [:]
  var recentTemplateIDs: [String] = []
  var paidRewardIDs: [String] = []
  var unlockedCosmetics: [String] = []
}

/// Persistent local store for mission completion, giver progression and once-only reward IDs.
final class RallyMissionProgressStore {
  static var storageKey:String { RRSlots.key("room_rallye.missions.progress.v1") }

  private let defaults: UserDefaults
  private let config: RallyMissionConfiguration
  private(set) var snapshot: RallyMissionProgressSnapshot

  init(defaults: UserDefaults = .standard, config: RallyMissionConfiguration = .default) {
    self.defaults = defaults
    self.config = config
    if let data = defaults.data(forKey: Self.storageKey),
       let decoded = try? JSONDecoder().decode(RallyMissionProgressSnapshot.self, from: data),
       decoded.schemaVersion == 1 {
      self.snapshot = decoded
    } else {
      self.snapshot = RallyMissionProgressSnapshot()
    }
  }

  func level(for giverID: RallyMissionGiverID) -> Int {
    let count = snapshot.giverProgress[giverID.rawValue]?.completedCount ?? 0
    return Int(rrMissionGiverLevel(Int32(count)))
  }

  func completedCount(for giverID: RallyMissionGiverID) -> Int {
    snapshot.giverProgress[giverID.rawValue]?.completedCount ?? 0
  }

  var totalCompleted: Int { snapshot.totalCompleted }
  var recentTemplateIDs: [String] { snapshot.recentTemplateIDs }
  var unlockedCosmetics: [String] { snapshot.unlockedCosmetics }

  func wasRewardPaid(_ rewardID: String) -> Bool {
    snapshot.paidRewardIDs.contains(rewardID)
  }

  @discardableResult
  func markRewardPaid(_ rewardID: String) -> Bool {
    guard !rewardID.isEmpty, !snapshot.paidRewardIDs.contains(rewardID) else { return false }
    snapshot.paidRewardIDs.append(rewardID)
    if snapshot.paidRewardIDs.count > config.maxRewardHistory {
      snapshot.paidRewardIDs.removeFirst(snapshot.paidRewardIDs.count - config.maxRewardHistory)
    }
    save()
    return true
  }

  func recordCompletion(definition: RallyMissionDefinition, cosmeticID: String?) {
    var giver = snapshot.giverProgress[definition.giverID.rawValue] ?? RallyGiverProgress()
    giver.recordCompletion()
    snapshot.giverProgress[definition.giverID.rawValue] = giver
    snapshot.totalCompleted += 1
    snapshot.completedByTemplate[definition.id, default: 0] += 1
    snapshot.recentTemplateIDs.removeAll { $0 == definition.id }
    snapshot.recentTemplateIDs.insert(definition.id, at: 0)
    if snapshot.recentTemplateIDs.count > config.maxRecentTemplateHistory {
      snapshot.recentTemplateIDs.removeLast(snapshot.recentTemplateIDs.count - config.maxRecentTemplateHistory)
    }
    if let cosmeticID, !cosmeticID.isEmpty, !snapshot.unlockedCosmetics.contains(cosmeticID) {
      snapshot.unlockedCosmetics.append(cosmeticID)
    }
    save()
  }

  func reset() {
    snapshot = RallyMissionProgressSnapshot()
    defaults.removeObject(forKey: Self.storageKey)
  }

  func save() {
    guard let data = try? JSONEncoder().encode(snapshot) else { return }
    defaults.set(data, forKey: Self.storageKey)
  }
}

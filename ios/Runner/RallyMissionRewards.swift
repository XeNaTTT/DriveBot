import Foundation

struct RallyMissionRewardRecord: Sendable, Equatable {
  let rewardID: String
  let title: String
  let baseAmount: Int
  let bonusAmount: Int
  let penaltyAmount: Int
  let totalAmount: Int
  let cosmeticID: String?
  let isWorldEvent: Bool

  func channelPayload() -> [String: Any] {
    var payload: [String: Any] = [
      "rewardID": rewardID,
      "title": title,
      "baseAmount": baseAmount,
      "bonusAmount": bonusAmount,
      "penaltyAmount": penaltyAmount,
      "totalAmount": totalAmount,
      "isWorldEvent": isWorldEvent,
    ]
    if let cosmeticID { payload["cosmeticID"] = cosmeticID }
    return payload
  }
}

/// Guarantees once-only mission & world-event reward payouts via both a bounded C11 ring buffer
/// and the persistent RallyMissionProgressStore.
final class RallyMissionRewards {
  private let progress: RallyMissionProgressStore
  private var ledger = RRMissionRewardLedger()
  private(set) var paidRecordsCount = 0

  init(progress: RallyMissionProgressStore) {
    self.progress = progress
  }

  private static func hashKey(_ value: String) -> UInt64 {
    // Stable FNV-1a 64-bit hash (deterministic across runs and platforms).
    var hash: UInt64 = 14695981039346656037
    for byte in value.utf8 {
      hash ^= UInt64(byte)
      hash &*= 1099511628211
    }
    return hash == 0 ? 1 : hash
  }

  @discardableResult
  func payoutMission(
    result: RallyMissionResult,
    rewardID: String,
    credit: (String, Int) -> Bool
  ) -> RallyMissionRewardRecord? {
    guard result.succeeded, result.totalReward > 0, !rewardID.isEmpty else { return nil }
    guard !progress.wasRewardPaid(rewardID) else { return nil }
    let key = Self.hashKey(rewardID)
    guard rrMissionRewardClaim(&ledger, key) else { return nil }
    guard credit(rewardID, result.totalReward) else { return nil }
    progress.markRewardPaid(rewardID)
    paidRecordsCount += 1
    return RallyMissionRewardRecord(
      rewardID: rewardID,
      title: result.definition.title,
      baseAmount: result.baseReward,
      bonusAmount: result.bonusReward,
      penaltyAmount: result.penaltyAmount,
      totalAmount: result.totalReward,
      cosmeticID: result.cosmeticUnlockedID,
      isWorldEvent: false
    )
  }

  @discardableResult
  func payoutWorldEvent(
    event: RallyWorldEvent,
    credit: (String, Int) -> Bool
  ) -> RallyMissionRewardRecord? {
    guard event.reward > 0, !progress.wasRewardPaid(event.rewardID) else { return nil }
    let key = Self.hashKey(event.rewardID)
    guard rrMissionRewardClaim(&ledger, key) else { return nil }
    guard credit(event.rewardID, event.reward) else { return nil }
    progress.markRewardPaid(event.rewardID)
    paidRecordsCount += 1
    return RallyMissionRewardRecord(
      rewardID: event.rewardID,
      title: event.kind.title,
      baseAmount: event.reward,
      bonusAmount: 0,
      penaltyAmount: 0,
      totalAmount: event.reward,
      cosmeticID: nil,
      isWorldEvent: true
    )
  }
}

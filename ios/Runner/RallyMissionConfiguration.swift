import Foundation

/// Central balancing parameters for Phase 5 dynamic missions and spontaneous open-world events.
struct RallyMissionConfiguration: Sendable {
  // World limits
  var maxWorldOffers = 3
  var maxActiveMainMissions = 1

  // Interaction & spatial thresholds (AR world metres)
  var offerApproachRadius: Float = 0.14
  var objectiveReachRadius: Float = 0.065
  var pickupStopSpeed: Float = 0.014
  var parkingStopSpeed: Float = 0.012
  var taxiStopSpeed: Float = 0.015
  var treasurePingMaxRadius: Float = 0.85
  var treasureCollectRadius: Float = 0.055
  var repairReachRadius: Float = 0.065
  var repairDuration: TimeInterval = 2.2
  var buildingVisitDuration: TimeInterval = 2.0

  // Progression thresholds (matching rrMissionGiverLevel)
  var giverLevelThresholds = [0, 3, 8, 15, 25]

  // Spontaneous open-world events
  var worldEventMinCooldown: TimeInterval = 90
  var worldEventMaxCooldown: TimeInterval = 180
  var worldEventLifetime: TimeInterval = 55
  var maxActiveWorldEvents = 1

  // Base & bonus rewards ($)
  var expressDeliveryBase = 750
  var expressDeliveryFastBonus = 250

  var taxiExtraSeconds: TimeInterval = 20
  var taxiBase = 500
  var taxiMaxTip = 300

  var vehicleAcquisitionMin = 1500
  var vehicleAcquisitionMax = 3000

  var cashTransportBase = 2500
  var cashTransportCleanBonus = 500

  var getawayBase = 2000

  var raceMin = 750
  var raceMax = 2500

  var stuntMin = 500
  var stuntMax = 2000

  var treasureCashReward = 1250

  var roadsideAssistanceBase = 600

  var precisionBase = 900
  var precisionFlawlessBonus = 400

  // Search & memory budgets
  var maxPlacementCells = 256
  var maxRelocationAttempts = 24
  var maxRecentTemplateHistory = 6
  var maxRewardHistory = 256
  var maxOfferGenerationCooldown: TimeInterval = 2.0
  var maxResultDisplayDuration: TimeInterval = 3.8

  // Anti-cheat & robustness
  var maxPlausibleVehicleSpeed: Float = 1.6
  var maxPlausibleFootSpeed: Float = 0.25
  var maxRelocationsPerObjective = 3

  static let `default` = RallyMissionConfiguration()

  func difficultyMultiplier(for difficulty: RallyMissionDifficulty) -> Float {
    rrMissionDifficultyScale(Int32(difficulty.rawValue))
  }
}

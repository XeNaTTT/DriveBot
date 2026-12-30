import Foundation
import simd

struct RallyTrafficVehicleDescriptor: Sendable {
  let id: UUID
  let position: SIMD3<Float>
  let modelName: String
  let colorName: String
}

/// Environment-aware mission generator.
/// Matches mission templates to scanned room geometry and verifies reachability of every objective.
final class RallyMissionGenerator {
  private let config: RallyMissionConfiguration
  private let catalog: [RallyMissionDefinition]
  private var seedCounter = 0

  init(
    config: RallyMissionConfiguration = .default,
    catalog: [RallyMissionDefinition] = RallyMissionCatalog.all
  ) {
    self.config = config
    self.catalog = catalog
  }

  func generateOffers(
    profile: RallyEnvironmentProfile,
    map: RallyFloorMap,
    playerPosition: SIMD3<Float>,
    vehicleProfile: String,
    vehicleWidth: Float,
    turnRadius: Float,
    brakingDistance: Float,
    trafficVehicles: [RallyTrafficVehicleDescriptor],
    progress: RallyMissionProgressStore,
    existingOffers: [RallyMissionOffer],
    currentJumpRecord: Double,
    playTime: TimeInterval
  ) -> [RallyMissionOffer] {
    let density = RallyRoomDensity.forCells(profile.confirmedCells)
    let maxOffers = min(config.maxWorldOffers, density.maxMissionOffers)
    let needed = maxOffers - existingOffers.count
    guard needed > 0, profile.confirmedCells >= 12 else { return [] }

    let locations = RallyMissionPlacement.selectOfferLocations(
      profile: profile,
      existing: existingOffers.map(\.markerPosition),
      playerPosition: playerPosition,
      maxCount: needed,
      minSpacing: density.minOfferSpacing
    )
    guard !locations.isEmpty else { return [] }

    var usedTemplateIDs = Set(existingOffers.map(\.definition.id))
    let recentIDs = progress.recentTemplateIDs
    var generated: [RallyMissionOffer] = []

    for location in locations {
      let candidates = rankedCandidates(
        profile: profile,
        progress: progress,
        excluding: usedTemplateIDs,
        recentIDs: recentIDs,
        trafficAvailable: !trafficVehicles.isEmpty
      )
      for definition in candidates {
        if let offer = buildOffer(
          definition: definition,
          marker: location.position,
          markerBuildingIndex: location.buildingIndex,
          profile: profile,
          map: map,
          playerPosition: playerPosition,
          vehicleProfile: vehicleProfile,
          vehicleWidth: vehicleWidth,
          turnRadius: turnRadius,
          brakingDistance: brakingDistance,
          trafficVehicles: trafficVehicles,
          currentJumpRecord: currentJumpRecord,
          playTime: playTime
        ) {
          usedTemplateIDs.insert(definition.id)
          generated.append(offer)
          break
        }
      }
    }
    return generated
  }

  private func rankedCandidates(
    profile: RallyEnvironmentProfile,
    progress: RallyMissionProgressStore,
    excluding: Set<String>,
    recentIDs: [String],
    trafficAvailable: Bool
  ) -> [RallyMissionDefinition] {
    let totalCompleted = progress.totalCompleted
    let filtered = catalog.filter { def in
      guard !excluding.contains(def.id) else { return false }
      guard progress.level(for: def.giverID) >= def.requiredGiverLevel else { return false }
      // Check required systems availability strictly.
      let required = def.requiredSystems
      if !profile.availableSystems.isSuperset(of: required) { return false }
      if def.kind == .vehicleAcquisition && !trafficAvailable { return false }
      // Avoid offering immediate repeat of the very last completed template.
      if let last = recentIDs.first, last == def.id { return false }
      return true
    }

    return filtered.sorted { lhs, rhs in
      let ls = suitabilityScore(lhs, profile: profile, totalCompleted: totalCompleted, recentIDs: recentIDs)
      let rs = suitabilityScore(rhs, profile: profile, totalCompleted: totalCompleted, recentIDs: recentIDs)
      if ls != rs { return ls > rs }
      seedCounter &+= 1
      return (lhs.id.hashValue ^ seedCounter) < (rhs.id.hashValue ^ seedCounter)
    }
  }

  private func suitabilityScore(
    _ def: RallyMissionDefinition,
    profile: RallyEnvironmentProfile,
    totalCompleted: Int,
    recentIDs: [String]
  ) -> Int {
    var score = 10
    // Easy-first onboarding for the first two completed missions.
    if totalCompleted < 2 {
      if def.difficulty == .easy { score += 40 }
      else if def.difficulty == .medium { score += 10 }
      else { score -= 25 }
    } else if def.difficulty == .hard {
      score += min(18, totalCompleted)
    }

    // Penalize recently played templates.
    if let idx = recentIDs.firstIndex(of: def.id) {
      score -= (6 - min(idx, 5)) * 5
    }

    // Match room geometry to mission kind (Section 16).
    if profile.hasLongCorridor && (def.raceVariant == .sprint || def.raceVariant == .timeTrial) {
      score += 24
    }
    if profile.hasModerateObstacles && (def.precisionVariant == .slalom || def.precisionVariant == .narrowGates) {
      score += 22
    }
    if profile.hasRamp && def.kind == .stuntChallenge && def.requiredSystems.contains(.ramp) {
      score += 28
    }
    if profile.hasMultipleBuildings && (def.kind == .expressDelivery || def.kind == .taxiRide || def.kind == .cashTransport) {
      score += 20
    }
    if profile.hasLargeArea && (def.raceVariant == .npcRace || def.kind == .getawayDriver) {
      score += 22
    }
    if profile.hasSecludedSpot && (def.kind == .treasureHunt || def.kind == .getawayDriver) {
      score += 20
    }
    return score
  }

  private func buildOffer(
    definition: RallyMissionDefinition,
    marker: SIMD3<Float>,
    markerBuildingIndex: Int?,
    profile: RallyEnvironmentProfile,
    map: RallyFloorMap,
    playerPosition: SIMD3<Float>,
    vehicleProfile: String,
    vehicleWidth: Float,
    turnRadius: Float,
    brakingDistance: Float,
    trafficVehicles: [RallyTrafficVehicleDescriptor],
    currentJumpRecord: Double,
    playTime: TimeInterval
  ) -> RallyMissionOffer? {
    let obstacles = profile.obstacles
    var targets: [SIMD3<Float>] = []
    var targetBuilding: Int?
    var targetVehicleID: UUID?
    var targetVehicleModel: String?
    var targetVehicleColor: String?
    var course: RallyCourse?
    var precision: RallyPrecisionLayout?
    var stuntTarget: Double = 1
    var estimatedLength: Float = 0.45
    var turns = 1
    var rampHint: String?

    switch definition.kind {
    case .taxiRide:
      targets = [marker]
      estimatedLength = 6
    case .expressDelivery:
      guard profile.buildings.count >= 2 else { return nil }
      let startB = profile.buildings.first { $0.index == markerBuildingIndex } ?? profile.buildings[0]
      guard let destB = profile.buildings.first(where: {
        $0.index != startB.index &&
        RallyMissionPlacement.isReachable(from: startB.entry, to: $0.entry, map: map, obstacles: obstacles, radius: 0.025)
      }) else { return nil }
      guard let path = RallyMissionPlacement.pathLength(from: startB.entry, to: destB.entry, map: map, obstacles: obstacles, radius: 0.025) else {
        return nil
      }
      targets = [startB.entry, destB.entry]
      targetBuilding = destB.index
      estimatedLength = path.length
      turns = path.turns

    case .cashTransport:
      guard !profile.buildings.isEmpty else { return nil }
      let pickupB = profile.buildings.first { $0.index == markerBuildingIndex } ?? profile.buildings[0]
      let dropoff: SIMD3<Float>
      if let other = profile.buildings.first(where: {
        $0.index != pickupB.index &&
        RallyMissionPlacement.isReachable(from: pickupB.entry, to: $0.entry, map: map, obstacles: obstacles, radius: 0.025)
      }) {
        dropoff = other.entry
        targetBuilding = other.index
      } else if let open = profile.openSpots.first(where: {
        simd_distance($0, pickupB.entry) >= 0.25 &&
        RallyMissionPlacement.isReachable(from: pickupB.entry, to: $0, map: map, obstacles: obstacles, radius: 0.025)
      }) {
        dropoff = open
      } else {
        return nil
      }
      let path = RallyMissionPlacement.pathLength(from: pickupB.entry, to: dropoff, map: map, obstacles: obstacles, radius: 0.025) ?? (0.5, 2)
      targets = [pickupB.entry, dropoff]
      targetBuilding = targetBuilding ?? pickupB.index
      estimatedLength = path.length
      turns = path.turns

    case .getawayDriver:
      guard profile.availableSystems.contains(.police) else { return nil }
      let pickup = profile.buildings.first(where: { $0.index == markerBuildingIndex })?.entry ?? marker
      guard let safeSpot = (profile.secludedSpots + profile.openSpots).first(where: {
        simd_distance($0, pickup) >= 0.28 &&
        RallyMissionPlacement.isReachable(from: pickup, to: $0, map: map, obstacles: obstacles, radius: 0.025)
      }) else { return nil }
      let path = RallyMissionPlacement.pathLength(from: pickup, to: safeSpot, map: map, obstacles: obstacles, radius: 0.025) ?? (0.55, 2)
      targets = [pickup, safeSpot]
      estimatedLength = path.length
      turns = path.turns

    case .vehicleAcquisition:
      guard let candidateCar = trafficVehicles.first(where: {
        RallyMissionPlacement.isReachable(from: playerPosition, to: $0.position, map: map, obstacles: obstacles, radius: 0.02)
      }) else { return nil }
      let garage = profile.garagePoint ?? marker
      let path = RallyMissionPlacement.pathLength(from: candidateCar.position, to: garage, map: map, obstacles: obstacles, radius: 0.025) ?? (0.5, 2)
      targets = [candidateCar.position, garage]
      targetVehicleID = candidateCar.id
      targetVehicleModel = candidateCar.modelName
      targetVehicleColor = candidateCar.colorName
      estimatedLength = path.length
      turns = path.turns

    case .roadsideAssistance:
      guard let spot = profile.openSpots.first(where: {
        RallyMissionPlacement.isReachable(from: playerPosition, to: $0, map: map, obstacles: obstacles, radius: 0.025)
      }) else { return nil }
      let path = RallyMissionPlacement.pathLength(from: playerPosition, to: spot, map: map, obstacles: obstacles, radius: 0.025) ?? (0.35, 1)
      targets = [spot]
      estimatedLength = path.length
      turns = path.turns

    case .treasureHunt:
      let candidates = profile.secludedSpots + profile.openSpots
      guard let treasure = candidates.first(where: {
        simd_distance($0, playerPosition) >= 0.18 &&
        RallyMissionPlacement.isReachable(from: playerPosition, to: $0, map: map, obstacles: obstacles, radius: 0.02)
      }) else { return nil }
      let path = RallyMissionPlacement.pathLength(from: playerPosition, to: treasure, map: map, obstacles: obstacles, radius: 0.02) ?? (0.4, 1)
      targets = [treasure]
      estimatedLength = path.length
      turns = path.turns

    case .precisionDriving:
      guard let variant = definition.precisionVariant,
            let layout = RallyMissionPlacement.buildPrecisionLayout(
              profile: profile,
              vehicleWidth: vehicleWidth,
              turnRadius: turnRadius,
              brakingDistance: brakingDistance,
              variant: variant,
              map: map
            ) else { return nil }
      precision = layout
      targets = [layout.targetZone]
      estimatedLength = max(0.35, profile.longestCorridorM * 0.7)
      turns = max(1, layout.cones.count / 2)

    case .raceChallenge:
      let clear: (SIMD3<Float>) -> Bool = { p in RallyMissionPlacement.isClear(p, obstacles: obstacles, margin: 0.022) }
      guard let planned = RallyCourse.plan(near: playerPosition, map: map, clear: clear) else {
        return nil
      }
      course = planned
      targets = [planned.start] + planned.gates
      estimatedLength = zip([planned.start] + planned.gates, planned.gates).reduce(Float(0)) {
        $0 + simd_distance($1.0, $1.1)
      }
      turns = max(1, planned.gates.count - 1)

    case .stuntChallenge:
      guard let variant = definition.stuntVariant else { return nil }
      if !profile.hasRamp {
        rampHint = RallyMissionCatalog.rampTipMessage
      }
      switch variant {
      case .jumpDistance:
        guard profile.hasRamp else { return nil }
        stuntTarget = definition.difficulty == .hard ? 0.25 : 0.15
      case .airtime:
        guard profile.hasRamp else { return nil }
        stuntTarget = definition.difficulty == .hard ? 0.55 : 0.35
      case .cleanLanding:
        guard profile.hasRamp else { return nil }
        stuntTarget = 1
      case .beatJumpRecord:
        guard profile.hasRamp else { return nil }
        stuntTarget = max(0.10, currentJumpRecord + 0.02)
      case .controlledDrift:
        stuntTarget = definition.difficulty == .easy ? 0.12 : 0.25
      case .stuntPoints:
        stuntTarget = 2000
      case .comboMultiplier:
        stuntTarget = 3
      }
      targets = [profile.ramp?.rampApex ?? marker]
      estimatedLength = 0.55
      turns = 2
    }

    let timeLimit = RallyMissionPlacement.computeTimeLimit(
      pathLength: estimatedLength,
      vehicleProfile: vehicleProfile,
      turnCount: turns,
      obstacleCount: Int(profile.obstacleDensity * 10),
      difficulty: definition.difficulty,
      config: config
    )

    let offer = RallyMissionOffer(
      id: UUID(),
      definition: definition,
      state: .offered,
      markerPosition: marker,
      buildingIndex: markerBuildingIndex,
      estimatedDistance: estimatedLength,
      timeLimit: definition.kind == .taxiRide ? timeLimit + config.taxiExtraSeconds : timeLimit,
      targetPoints: targets,
      targetBuildingIndex: targetBuilding,
      targetVehicleID: targetVehicleID,
      targetVehicleModel: targetVehicleModel,
      targetVehicleColor: targetVehicleColor,
      raceCourse: course,
      rampCandidate: profile.ramp,
      rampHint: rampHint,
      precisionLayout: precision,
      stuntTargetValue: stuntTarget,
      createdAtPlayTime: playTime
    )
    guard !obstacles.contains(where: { offer.overlaps($0) }) else { return nil }
    return offer
  }
}
